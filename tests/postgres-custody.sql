-- Local Docker Desktop only; run as infrastructure operator after provisioning/migration.
-- All fixture mutations roll back. This tests atomic fan-out, not crash durability.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL ROLE nl_message_queue_migration;
INSERT INTO message_queue.subscription(tenant_id,subscription_id,consumer_id,producer_id,event_type,schema_version,classification,revision,active)
VALUES ('mq-fixture-a','logging','logging','fixture','created',1,'internal',1,true),
 ('mq-fixture-a','audit','audit','fixture','created',1,'internal',1,true),
 ('mq-fixture-b','foreign','foreign','fixture','created',1,'internal',1,true),
 ('mq-fixture-a','inactive','inactive','fixture','created',1,'internal',1,false);
RESET ROLE;
SET LOCAL ROLE nl_message_queue_runtime;
DO $$
DECLARE
 c jsonb := '{"checkpoint":"cp1","commitmentEvidence":"fixture-commit","event":{"tenantId":"mq-fixture-a","producerId":"fixture","eventId":"event1","eventType":"created","schemaVersion":1,"classification":"internal","resourceId":"r1","resourceRevision":"1","correlationId":"c1","occurredAt":{"instant":"2026-12-03T09:00:00Z","quality":"qualified","evidenceId":"fixture"},"payload":{"test":true}}}';
 t jsonb := '{"instant":"2026-12-03T09:00:00Z","quality":"qualified","evidenceId":"fixture"}';
 a jsonb; b jsonb;
BEGIN
 a:=message_queue.accept_committed(c,t);
 b:=message_queue.accept_committed(c,t);
 IF a->>'state' IS DISTINCT FROM 'accepted' OR a IS DISTINCT FROM b THEN RAISE EXCEPTION 'Custody or idempotency failed'; END IF;
 b:=message_queue.accept_committed(jsonb_set(c,'{event,payload}','{"test":false}'),t);
 IF b->>'code' IS DISTINCT FROM 'identity-conflict' THEN RAISE EXCEPTION 'Conflicting duplicate accepted'; END IF;
 IF has_schema_privilege(current_user,'pgmq','USAGE') OR has_table_privilege(current_user,'message_queue.custody','SELECT') THEN RAISE EXCEPTION 'Runtime has excessive private storage privileges'; END IF;
 BEGIN
  PERFORM * FROM message_queue.custody;
  RAISE EXCEPTION 'Runtime direct custody access allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM * FROM pgmq.q_nl_message_queue_delivery;
  RAISE EXCEPTION 'Runtime direct PGMQ access allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $$;
RESET ROLE;
SET LOCAL ROLE nl_message_queue_migration;
DO $$
DECLARE n integer;
BEGIN
 SELECT count(*) INTO n FROM message_queue.delivery d JOIN message_queue.custody c ON c.transport_id=d.transport_id
 WHERE c.tenant_id='mq-fixture-a' AND c.event_id='event1';
 IF n<>2 THEN RAISE EXCEPTION 'Expected exactly two independent deliveries, got %',n; END IF;
 SELECT count(*) INTO n FROM message_queue.delivery d JOIN message_queue.custody c ON c.transport_id=d.transport_id
 JOIN pgmq.q_nl_message_queue_delivery q ON q.msg_id=d.provider_message_id AND q.message->>'deliveryId'=d.delivery_id::text
 WHERE c.tenant_id='mq-fixture-a' AND c.event_id='event1' AND d.subscription_id IN ('logging','audit');
 IF n<>2 THEN RAISE EXCEPTION 'Expected two private queue pointers, got %',n; END IF;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: custody, duplicate reconciliation, scoped fan-out and private transport access'
