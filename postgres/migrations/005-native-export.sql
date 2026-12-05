\set ON_ERROR_STOP on
BEGIN;
-- Only fixed redacted projections; search operates over authorised fields, never payloads.
CREATE OR REPLACE FUNCTION message_queue.query_history(p_tenant text,p_kind text,p_cursor text,p_limit integer,p_search text,p_state text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE items jsonb;
BEGIN
 IF nullif(p_tenant,'') IS NULL OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1001
 OR p_search IS NULL OR length(p_search)>256 OR p_state IS NULL
 OR (p_state<>'' AND (p_kind<>'deliveries' OR p_state NOT IN ('pending','leased','acknowledged','retry-wait','quarantined','unknown','revoked')))
 OR (p_kind IN ('overview','administration') AND (p_cursor IS NOT NULL OR p_search<>'' OR p_state<>'')) THEN RETURN NULL; END IF;
 IF p_kind='deliveries' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(y) ORDER BY y."deliveryId"),'[]'::jsonb) INTO items FROM (
   SELECT x.* FROM (SELECT d.delivery_id::text AS "deliveryId",c.transport_id AS "transportId",c.event_id AS "eventId",c.producer_id AS "producerId",c.envelope->>'correlationId' AS "correlationId",d.subscription_id AS "subscriptionId",d.consumer_id AS "consumerId",d.state,d.attempts,d.replay_count AS "replayCount",c.accepted_at AS "acceptedAt",c.clock_evidence AS "clockEvidence"
   FROM message_queue.delivery d JOIN message_queue.custody c ON c.transport_id=d.transport_id WHERE d.tenant_id=p_tenant) x WHERE (p_cursor IS NULL OR x."deliveryId" ::uuid>p_cursor::uuid) AND (p_search='' OR EXISTS (SELECT 1 FROM jsonb_each_text(to_jsonb(x)) f WHERE position(lower(p_search) in lower(f.value))>0)) AND (p_state='' OR x.state=p_state) ORDER BY x."deliveryId" LIMIT p_limit
  ) y;
 ELSIF p_kind='custody' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(y) ORDER BY y."transportId"),'[]'::jsonb) INTO items FROM (
   SELECT x.* FROM (SELECT transport_id::text AS "transportId",producer_id AS "producerId",event_id AS "eventId",envelope->>'eventType' AS "eventType",envelope->>'correlationId' AS "correlationId",accepted_at AS "acceptedAt",clock_evidence AS "clockEvidence"
   FROM message_queue.custody WHERE tenant_id=p_tenant) x WHERE (p_cursor IS NULL OR x."transportId" ::uuid>p_cursor::uuid) AND (p_search='' OR EXISTS (SELECT 1 FROM jsonb_each_text(to_jsonb(x)) f WHERE position(lower(p_search) in lower(f.value))>0)) AND (p_state='') ORDER BY x."transportId" LIMIT p_limit
  ) y;
 ELSIF p_kind='controls' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(y) ORDER BY y."controlId"),'[]'::jsonb) INTO items FROM (
   SELECT x.* FROM (SELECT control_id::text AS "controlId",action,target_id AS "targetId",policy_revision AS "policyRevision",occurred_at AS "occurredAt",clock_evidence AS "clockEvidence",audit_state AS "auditState"
   FROM message_queue.control_event WHERE tenant_id=p_tenant) x WHERE (p_cursor IS NULL OR x."controlId" ::uuid>p_cursor::uuid) AND (p_search='' OR EXISTS (SELECT 1 FROM jsonb_each_text(to_jsonb(x)) f WHERE position(lower(p_search) in lower(f.value))>0)) AND (p_state='') ORDER BY x."controlId" LIMIT p_limit
  ) y;
 ELSIF p_kind='subscriptions' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(y) ORDER BY y."subscriptionId"),'[]'::jsonb) INTO items FROM (
   SELECT x.* FROM (SELECT subscription_id AS "subscriptionId",consumer_id AS "consumerId",producer_id AS "producerId",event_type AS "eventType",schema_version AS "schemaVersion",classification,revision,active FROM message_queue.subscription
   WHERE tenant_id=p_tenant) x WHERE (p_cursor IS NULL OR x."subscriptionId" >p_cursor) AND (p_search='' OR EXISTS (SELECT 1 FROM jsonb_each_text(to_jsonb(x)) f WHERE position(lower(p_search) in lower(f.value))>0)) AND (p_state='') ORDER BY x."subscriptionId" LIMIT p_limit
  ) y;
 ELSIF p_kind='attempts' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(y) ORDER BY y."attemptId"),'[]'::jsonb) INTO items FROM (
   SELECT x.* FROM (SELECT a.attempt_id::text AS "attemptId",a.delivery_id AS "deliveryId",a.ordinal,a.started_at AS "startedAt",a.finished_at AS "finishedAt",a.clock_evidence AS "clockEvidence",a.finish_evidence AS "finishEvidence",a.outcome FROM message_queue.attempt a JOIN message_queue.delivery d ON d.delivery_id=a.delivery_id
   WHERE d.tenant_id=p_tenant) x WHERE (p_cursor IS NULL OR x."attemptId" ::uuid>p_cursor::uuid) AND (p_search='' OR EXISTS (SELECT 1 FROM jsonb_each_text(to_jsonb(x)) f WHERE position(lower(p_search) in lower(f.value))>0)) AND (p_state='') ORDER BY x."attemptId" LIMIT p_limit
  ) y;
 ELSIF p_kind='administration' THEN
  RETURN message_queue.history(p_tenant,p_kind,NULL,1);
 ELSIF p_kind='overview' THEN
  RETURN message_queue.history(p_tenant,p_kind,NULL,1);
 ELSE RETURN NULL;
 END IF;
 RETURN items;
END $$;
-- Commit release intent before returning any export bytes. This is MQ-owned evidence, not Audit custody.
CREATE OR REPLACE FUNCTION message_queue.record_export(p_record jsonb,p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE cid uuid; 
BEGIN
 IF p_time->>'quality' IS DISTINCT FROM 'qualified' OR nullif(p_time->>'evidenceId','') IS NULL
 OR nullif(p_time->>'instant','') IS NULL OR nullif(p_record->>'tenantId','') IS NULL
 OR nullif(p_record->>'actorId','') IS NULL OR nullif(p_record->>'policyRevision','') IS NULL
 OR p_record->>'kind' NOT IN ('deliveries','custody','controls','subscriptions','attempts','overview','administration')
 OR p_record->>'format' NOT IN ('csv','json') OR p_record->>'scope' NOT IN ('page','matching','all')
 OR (p_record->>'digest') IS NULL OR p_record->>'digest' !~ '^[a-f0-9]{64}$'
 OR (p_record->>'rowCount') IS NULL OR (p_record->>'rowCount')::integer NOT BETWEEN 0 AND 1000
 OR octet_length(p_record::text)>8192 THEN RETURN NULL; END IF;
 INSERT INTO message_queue.control_event(tenant_id,actor_id,action,target_id,reason,policy_revision,occurred_at,clock_evidence,request_id,request_body)
 VALUES(p_record->>'tenantId',p_record->>'actorId','history-export',p_record->>'kind',
 'Authorised export release intent: '||(p_record-'tenantId'-'actorId'-'policyRevision')::text,
 p_record->>'policyRevision',(p_time->>'instant')::timestamptz,p_time->>'evidenceId',pg_catalog.gen_random_uuid()::text,p_record)
 RETURNING control_id INTO cid;
 RETURN jsonb_build_object('controlId',cid,'auditState','pending');
END $$;
REVOKE ALL ON FUNCTION message_queue.query_history(text,text,text,integer,text,text),message_queue.record_export(jsonb,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION message_queue.query_history(text,text,text,integer,text,text),message_queue.record_export(jsonb,jsonb) TO nl_message_queue_runtime;
COMMIT;
