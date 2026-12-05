-- Rollback-only tests; synthetic times deliberately exercise policy boundaries without waiting.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL ROLE nl_message_queue_migration;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM pgmq.q_nl_message_queue_delivery) THEN RAISE EXCEPTION 'Fixture requires an empty development transport queue'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE nl_message_queue_runtime;
DO $$
DECLARE t jsonb:=jsonb_build_object('quality','qualified','instant',clock_timestamp(),'evidenceId','synthetic-policy-fixture');
 future_time jsonb; settings jsonb:='{"maxClaimBytes":262144,"maxFanout":1,"maxActiveDeliveries":1,"maxCustody":1,"maxAttempts":1,"maxReplays":0,"retryBaseSeconds":1,"retryMaxSeconds":1,"retentionDays":1}';
 base jsonb:='{"tenantId":"mq-policy-fixture","actorId":"fixture-admin","reason":"policy fixture","policyRevision":"1"}';
 req jsonb; result jsonb; receipt jsonb; claim jsonb; lease jsonb; target text;
BEGIN
 future_time:=jsonb_set(t,'{instant}',to_jsonb((t->>'instant')::timestamptz+interval '2 days'));
 claim:=jsonb_build_object('checkpoint','cp','commitmentEvidence','fixture','event',jsonb_build_object(
 'tenantId','mq-policy-fixture','producerId','fixture','eventId','e','eventType','created','schemaVersion',1,
 'classification','internal','resourceId','r','resourceRevision','1','correlationId','corr','occurredAt',t,'payload',jsonb_build_object('secret','fixture-payload')));
 req:=base||jsonb_build_object('action','configuration-apply','targetId','configuration','requestId','policy1','expectedRevision',0,'configurationRevision','fixture-source-1','settings',settings);
 result:=message_queue.control(req||jsonb_build_object('settings',settings||'{"maxAttempts":6}'),t);
 IF result->>'state' IS DISTINCT FROM 'refused' THEN RAISE EXCEPTION 'Unsafe policy accepted'; END IF;
 result:=message_queue.control(req,t);
 IF result->>'state' IS DISTINCT FROM 'committed' OR message_queue.control(req,t) IS DISTINCT FROM result THEN RAISE EXCEPTION 'Policy apply/idempotency failed'; END IF;
 IF message_queue.control(req||'{"requestId":"stale"}',t)->>'code' IS DISTINCT FROM 'revision-conflict' THEN RAISE EXCEPTION 'Policy CAS failed'; END IF;
 IF message_queue.query_history('mq-policy-fixture','overview',NULL,1,'','')->0->>'configurationSourceRevision' IS DISTINCT FROM 'fixture-source-1' THEN RAISE EXCEPTION 'Applied policy provenance missing'; END IF;
 IF message_queue.history('other-policy-tenant','overview',NULL,1)->0->>'configurationRevision' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'Policy leaked across tenant'; END IF;
 req:=base||'{"action":"subscription-put","requestId":"sub","targetId":"consumer","consumerId":"consumer","producerId":"fixture","eventType":"created","schemaVersion":1,"classification":"internal","expectedRevision":0}';
 IF message_queue.control(req,t)->>'state' IS DISTINCT FROM 'committed' THEN RAISE EXCEPTION 'Subscription failed'; END IF;
 receipt:=message_queue.accept_committed(claim,t);
 IF receipt->>'state' IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION 'Policy custody failed'; END IF;
 target:=receipt->>'transportId';
 IF message_queue.accept_committed(jsonb_set(claim,'{event,eventId}','"e2"'),t)->>'code' IS DISTINCT FROM 'backpressure' THEN RAISE EXCEPTION 'Configured capacity not enforced'; END IF;
 req:=base||jsonb_build_object('action','payload-retire','requestId','early','targetId',target,'expectedRevision',0);
 IF message_queue.control(req,future_time)->>'code' IS DISTINCT FROM 'retirement-ineligible' THEN RAISE EXCEPTION 'Outstanding delivery retired'; END IF;
 lease:=message_queue.lease_next(t);
 IF lease IS NULL THEN RAISE EXCEPTION 'Lease failed'; END IF;
 result:=message_queue.finish_attempt((lease->>'deliveryId')::uuid,(lease->>'attemptId')::uuid,'mq-policy-fixture','consumer','acknowledged',t);
 IF result->>'state' IS DISTINCT FROM 'committed' THEN RAISE EXCEPTION 'Ack failed'; END IF;
 IF message_queue.control(req,t)->>'code' IS DISTINCT FROM 'retirement-ineligible' THEN RAISE EXCEPTION 'Early retirement accepted'; END IF;
 result:=message_queue.control(base||jsonb_build_object('action','preservation-hold','targetId',target,'requestId','hold','expectedRevision',0),t);
 IF result->>'state' IS DISTINCT FROM 'committed' THEN RAISE EXCEPTION 'Hold failed'; END IF;
 IF message_queue.control(req||'{"expectedRevision":1}',future_time)->>'code' IS DISTINCT FROM 'retirement-ineligible' THEN RAISE EXCEPTION 'Hold not enforced'; END IF;
 IF message_queue.control(base||jsonb_build_object('action','preservation-release','targetId',target,'requestId','release','expectedRevision',1),future_time)->>'state' IS DISTINCT FROM 'committed' THEN RAISE EXCEPTION 'Release failed'; END IF;
 result:=message_queue.control(req||'{"expectedRevision":2}',future_time);
 IF result->>'state' IS DISTINCT FROM 'committed' OR result->>'auditState' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Retirement not committed with Audit recovery'; END IF;
 IF message_queue.accept_committed(claim,future_time) IS DISTINCT FROM receipt THEN RAISE EXCEPTION 'Retired identity did not reconcile'; END IF;
 IF message_queue.accept_committed(jsonb_set(claim,'{event,payload}','{}'),future_time)->>'code' IS DISTINCT FROM 'identity-conflict' THEN RAISE EXCEPTION 'Retired identity conflict not rejected'; END IF;
 result:=message_queue.query_history('mq-policy-fixture','custody',NULL,1,'','')->0;
 IF result->>'payloadRetiredAt' IS NULL OR result->>'lifecycleRevision' IS DISTINCT FROM '3' OR result ? 'payload' OR result ? 'retiredEnvelopeDigest' THEN RAISE EXCEPTION 'Redacted lifecycle projection failed'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE nl_message_queue_migration;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM message_queue.custody WHERE tenant_id='mq-policy-fixture' AND (envelope ? 'payload' OR retired_envelope_digest IS NULL)) THEN RAISE EXCEPTION 'Payload retained after retirement'; END IF;
 -- Create an isolated inconsistency only inside this rollback fixture.
 UPDATE message_queue.delivery SET provider_message_id=-1 WHERE tenant_id='mq-policy-fixture';
 IF message_queue.history('mq-policy-fixture','overview',NULL,1)->0->>'providerEvidence' IS DISTINCT FROM 'degraded' THEN RAISE EXCEPTION 'Inconsistent pointer not reported'; END IF;
 IF message_queue.history('other-policy-tenant','overview',NULL,1)->0->>'providerEvidence' IS DISTINCT FROM 'pointer-check-passed' THEN RAISE EXCEPTION 'Provider observation disclosed other tenant'; END IF;
 UPDATE message_queue.delivery SET provider_message_id=NULL WHERE tenant_id='mq-policy-fixture';
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: bounded effective policy, preservation, retirement and stable custody reconciliation'
