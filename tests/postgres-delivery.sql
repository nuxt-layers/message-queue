-- Rollback-only acceptance for a dedicated local development queue. Never run against live traffic.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL ROLE nl_message_queue_migration;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM pgmq.q_nl_message_queue_delivery) THEN RAISE EXCEPTION 'Fixture requires an empty development transport queue'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE nl_message_queue_runtime;
DO $$
DECLARE t jsonb:=jsonb_build_object('quality','qualified','instant',clock_timestamp(),'evidenceId','synthetic-local-fixture');
 c jsonb:='{"checkpoint":"cp","commitmentEvidence":"fixture","event":{"tenantId":"mq-delivery-fixture","producerId":"fixture","eventId":"e","eventType":"created","schemaVersion":1,"classification":"internal","resourceId":"r","resourceRevision":"1","correlationId":"corr","occurredAt":{"instant":"2026-12-03T09:00:00Z","quality":"qualified","evidenceId":"fixture"},"payload":{"fixture":true}}}';
 req jsonb:='{"tenantId":"mq-delivery-fixture","actorId":"fixture-admin","requestId":"s1","targetId":"logging","reason":"fixture","policyRevision":"1","action":"subscription-put","expectedRevision":0,"consumerId":"logging","producerId":"fixture","eventType":"created","schemaVersion":1,"classification":"internal"}';
 a jsonb;b jsonb;l jsonb;m jsonb;result jsonb;id uuid;first_id uuid;attempt uuid;
BEGIN
 a:=message_queue.control(req,t);
 IF a->>'state' IS DISTINCT FROM 'committed' OR message_queue.control(req,t) IS DISTINCT FROM a THEN RAISE EXCEPTION 'Control idempotency failed'; END IF;
 b:=message_queue.control(req||'{"requestId":"s2","targetId":"audit","consumerId":"audit"}',t);
 IF b->>'state' IS DISTINCT FROM 'committed' THEN RAISE EXCEPTION 'Second subscription failed'; END IF;
 result:=message_queue.accept_committed(c,t);
 IF result->>'state' IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION 'Custody failed'; END IF;
 l:=message_queue.lease_next(t);
 IF l IS NULL OR l->>'tenantId' IS DISTINCT FROM 'mq-delivery-fixture' THEN RAISE EXCEPTION 'Lease missing'; END IF;
 id:=(l->>'deliveryId')::uuid;first_id:=id;attempt:=(l->>'attemptId')::uuid;
 IF message_queue.disclose(id,attempt,t) IS DISTINCT FROM c->'event' THEN RAISE EXCEPTION 'Delivery missing'; END IF;
 result:=message_queue.finish_attempt(id,attempt,'wrong-tenant',l->>'consumerId','acknowledged',t);
 IF result->>'state' IS DISTINCT FROM 'refused' THEN RAISE EXCEPTION 'Cross-tenant ack accepted'; END IF;
 result:=message_queue.finish_attempt(id,attempt,l->>'tenantId',l->>'consumerId','acknowledged',t);
 IF result->>'state' IS DISTINCT FROM 'committed' OR message_queue.finish_attempt(id,attempt,l->>'tenantId',l->>'consumerId','acknowledged',t) IS DISTINCT FROM result THEN RAISE EXCEPTION 'Ack idempotency failed'; END IF;
 l:=message_queue.lease_next(t);
 IF l IS NULL OR l->>'consumerId' IS NULL OR (l->>'deliveryId')::uuid=first_id THEN RAISE EXCEPTION 'Independent fan-out failed'; END IF;
 id:=(l->>'deliveryId')::uuid;attempt:=(l->>'attemptId')::uuid;
 result:=message_queue.finish_attempt(id,attempt,l->>'tenantId',l->>'consumerId','quarantined',t);
 IF result->>'state' IS DISTINCT FROM 'committed' THEN RAISE EXCEPTION 'Quarantine failed'; END IF;
 result:=message_queue.control(jsonb_build_object('tenantId',l->>'tenantId','actorId','fixture-admin','requestId','replay1','targetId',id,'reason','fixture replay','policyRevision','1','action','replay'),t);
 IF result->>'state' IS DISTINCT FROM 'committed' OR result->>'auditState' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Replay failed'; END IF;
 m:=message_queue.lease_next(t);
 IF m IS NULL OR m->>'deliveryId' IS DISTINCT FROM id::text OR m->>'attemptId' IS NOT DISTINCT FROM attempt::text THEN RAISE EXCEPTION 'Replay identity failed'; END IF;
 IF jsonb_array_length(message_queue.history('wrong-tenant','deliveries',NULL,100))<>0 THEN RAISE EXCEPTION 'History escaped tenant scope'; END IF;
 IF jsonb_array_length(message_queue.history('mq-delivery-fixture','attempts',NULL,100))<>3 THEN RAISE EXCEPTION 'Attempt history missing'; END IF;
 result:=message_queue.history('mq-delivery-fixture','overview',NULL,50)->0;
 IF result->>'custodyCount' IS DISTINCT FROM '1' OR result->>'activeSubscriptions' IS DISTINCT FROM '2'
 OR result->>'pendingAudit' IS DISTINCT FROM '3' OR result->'deliveryCounts'->>'acknowledged' IS DISTINCT FROM '1'
 OR result->'deliveryCounts'->>'leased' IS DISTINCT FROM '1' OR result->>'providerEvidence' IS DISTINCT FROM 'pointer-check-passed' THEN RAISE EXCEPTION 'Overview aggregate incorrect'; END IF;
 result:=message_queue.history('wrong-tenant','overview',NULL,50)->0;
 IF result->>'custodyCount' IS DISTINCT FROM '0' OR result->>'activeSubscriptions' IS DISTINCT FROM '0'
 OR result->>'pendingAudit' IS DISTINCT FROM '0' OR result->'deliveryCounts' IS DISTINCT FROM '{}'::jsonb THEN RAISE EXCEPTION 'Overview escaped tenant scope'; END IF;
 IF jsonb_array_length(message_queue.audit_pending('mq-delivery-fixture',100))<>3 THEN RAISE EXCEPTION 'Audit evidence missing'; END IF;
 IF NOT message_queue.audit_receipt('mq-delivery-fixture',(a->>'controlId')::uuid,'accepted','fixture-audit-receipt',t) THEN RAISE EXCEPTION 'Audit checkpoint failed'; END IF;
 IF jsonb_array_length(message_queue.audit_pending('mq-delivery-fixture',100))<>2 THEN RAISE EXCEPTION 'Audit checkpoint not independent'; END IF;
 IF message_queue.audit_receipt('mq-delivery-fixture',(a->>'controlId')::uuid,'unknown',NULL,t) THEN RAISE EXCEPTION 'Accepted Audit receipt downgraded'; END IF;
 result:=message_queue.query_history('mq-delivery-fixture','deliveries',NULL,1001,'fixture','acknowledged');
 IF jsonb_array_length(result)<>1 OR result->0->>'state' IS DISTINCT FROM 'acknowledged' OR result->0 ? 'payload' THEN RAISE EXCEPTION 'Filtered redacted query incorrect'; END IF;
 IF jsonb_array_length(message_queue.query_history('wrong-tenant','custody',NULL,1001,'',''))<>0 THEN RAISE EXCEPTION 'Query escaped tenant'; END IF;
 IF jsonb_array_length(message_queue.query_history('mq-delivery-fixture','subscriptions',NULL,1,'',''))<>1 THEN RAISE EXCEPTION 'Query limit incorrect'; END IF;
 IF jsonb_array_length(message_queue.query_history('mq-delivery-fixture','subscriptions','audit',100,'',''))<>1 THEN RAISE EXCEPTION 'Query cursor incorrect'; END IF;
 result:=message_queue.record_export(jsonb_build_object('tenantId','mq-delivery-fixture','actorId','fixture-admin','policyRevision','1','kind','custody','format','json','scope','all','digest',repeat('a',64),'filterDigest',repeat('b',64),'rowCount',1,'observedAt',t->>'instant'),t);
 IF result->>'auditState' IS DISTINCT FROM 'pending' OR jsonb_array_length(message_queue.audit_pending('mq-delivery-fixture',100))<>3 THEN RAISE EXCEPTION 'Export release evidence missing'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: independent delivery, replay, history, scope and Audit evidence'
