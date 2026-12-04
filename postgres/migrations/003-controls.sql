\set ON_ERROR_STOP on
BEGIN;
-- The host verifies actor, fresh assurance, policy and any independent approval
-- before invoking these private workload functions. Control evidence is committed atomically.
ALTER TABLE message_queue.control_event ADD COLUMN IF NOT EXISTS request_id text;
ALTER TABLE message_queue.control_event ADD COLUMN IF NOT EXISTS request_body jsonb;
CREATE UNIQUE INDEX IF NOT EXISTS mq_control_request ON message_queue.control_event(tenant_id,request_id);
CREATE OR REPLACE FUNCTION message_queue.control(p_request jsonb,p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE tenant text:=p_request->>'tenantId'; action_name text:=p_request->>'action'; target text:=p_request->>'targetId';
 req text:=p_request->>'requestId'; now_at timestamptz; prior message_queue.control_event%ROWTYPE;
 d message_queue.delivery%ROWTYPE; s message_queue.subscription%ROWTYPE; mid bigint; cid uuid; revision bigint;
BEGIN
 IF p_time->>'quality' IS DISTINCT FROM 'qualified' OR nullif(p_time->>'evidenceId','') IS NULL OR nullif(p_time->>'instant','') IS NULL
 OR nullif(tenant,'') IS NULL OR nullif(target,'') IS NULL OR nullif(req,'') IS NULL
 OR nullif(p_request->>'actorId','') IS NULL OR nullif(p_request->>'reason','') IS NULL OR nullif(p_request->>'policyRevision','') IS NULL
 OR action_name IS NULL OR action_name NOT IN ('subscription-put','subscription-revoke','replay','dispatch-pause','dispatch-resume')
 OR octet_length(p_request::text)>16384 THEN RETURN jsonb_build_object('state','refused'); END IF;
 now_at:=(p_time->>'instant')::timestamptz;
 PERFORM pg_advisory_xact_lock(174302,1);
 SELECT * INTO prior FROM message_queue.control_event WHERE tenant_id=tenant AND request_id=req;
 IF FOUND THEN
  IF prior.request_body IS DISTINCT FROM p_request THEN RETURN jsonb_build_object('state','refused','code','request-conflict'); END IF;
  RETURN jsonb_build_object('state','committed','controlId',prior.control_id,'auditState',prior.audit_state);
 END IF;
 IF action_name IN ('subscription-put','subscription-revoke') THEN
  LOCK TABLE message_queue.subscription IN SHARE ROW EXCLUSIVE MODE;
  SELECT * INTO s FROM message_queue.subscription WHERE tenant_id=tenant AND subscription_id=target;
  revision:=coalesce(s.revision,0);
  IF p_request->>'expectedRevision' IS DISTINCT FROM revision::text THEN RETURN jsonb_build_object('state','refused','code','revision-conflict'); END IF;
  IF action_name='subscription-put' THEN
   IF nullif(p_request->>'consumerId','') IS NULL OR nullif(p_request->>'producerId','') IS NULL OR nullif(p_request->>'eventType','') IS NULL
    OR nullif(p_request->>'classification','') IS NULL OR jsonb_typeof(p_request->'schemaVersion') IS DISTINCT FROM 'number'
    OR (p_request->>'schemaVersion')::integer<1 THEN RETURN jsonb_build_object('state','refused'); END IF;
   INSERT INTO message_queue.subscription(tenant_id,subscription_id,consumer_id,producer_id,event_type,schema_version,classification,revision,active)
   VALUES(tenant,target,p_request->>'consumerId',p_request->>'producerId',p_request->>'eventType',(p_request->>'schemaVersion')::integer,p_request->>'classification',revision+1,true)
   ON CONFLICT(tenant_id,subscription_id) DO UPDATE SET consumer_id=excluded.consumer_id,producer_id=excluded.producer_id,event_type=excluded.event_type,schema_version=excluded.schema_version,classification=excluded.classification,revision=excluded.revision,active=true;
  ELSE
   IF revision=0 THEN RETURN jsonb_build_object('state','refused'); END IF;
   UPDATE message_queue.subscription SET active=false,revision=revision+1 WHERE tenant_id=tenant AND subscription_id=target;
  END IF;
 ELSIF action_name IN ('dispatch-pause','dispatch-resume') THEN
  IF target IS DISTINCT FROM 'dispatch' THEN RETURN jsonb_build_object('state','refused'); END IF;
  SELECT p.revision INTO revision FROM message_queue.dispatch_policy p WHERE p.tenant_id=tenant;
  revision:=coalesce(revision,0);
  IF p_request->>'expectedRevision' IS DISTINCT FROM revision::text THEN RETURN jsonb_build_object('state','refused','code','revision-conflict'); END IF;
  INSERT INTO message_queue.dispatch_policy(tenant_id,paused,revision) VALUES(tenant,action_name='dispatch-pause',revision+1)
  ON CONFLICT(tenant_id) DO UPDATE SET paused=excluded.paused,revision=excluded.revision;
 ELSE
  LOCK TABLE message_queue.subscription IN SHARE MODE;
  SELECT * INTO d FROM message_queue.delivery WHERE tenant_id=tenant AND delivery_id=target::uuid FOR UPDATE;
  IF NOT FOUND OR d.state<>'quarantined' OR d.replay_count>=3 OR d.provider_message_id IS NOT NULL THEN RETURN jsonb_build_object('state','refused'); END IF;
  IF NOT EXISTS(SELECT 1 FROM message_queue.subscription x WHERE x.tenant_id=d.tenant_id AND x.subscription_id=d.subscription_id AND x.active AND x.revision=d.subscription_revision AND x.consumer_id=d.consumer_id) THEN RETURN jsonb_build_object('state','refused','code','subscription-changed'); END IF;
  SELECT * INTO STRICT mid FROM pgmq.send('nl_message_queue_delivery',jsonb_build_object('deliveryId',d.delivery_id),NULL::jsonb,clock_timestamp());
  UPDATE message_queue.delivery SET state='pending',cycle_attempts=0,replay_count=replay_count+1,provider_message_id=mid WHERE delivery_id=d.delivery_id;
 END IF;
 INSERT INTO message_queue.control_event(tenant_id,actor_id,action,target_id,reason,policy_revision,occurred_at,clock_evidence,request_id,request_body)
 VALUES(tenant,p_request->>'actorId',action_name,target,p_request->>'reason',p_request->>'policyRevision',now_at,p_time->>'evidenceId',req,p_request)
 RETURNING control_id INTO cid;
 RETURN jsonb_build_object('state','committed','controlId',cid,'auditState','pending');
END $$;
CREATE OR REPLACE FUNCTION message_queue.history(p_tenant text,p_kind text,p_cursor text,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE items jsonb;
BEGIN
 IF nullif(p_tenant,'') IS NULL OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RETURN NULL; END IF;
 IF p_kind='deliveries' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."deliveryId"),'[]'::jsonb) INTO items FROM (
   SELECT d.delivery_id::text AS "deliveryId",c.transport_id AS "transportId",c.event_id AS "eventId",c.producer_id AS "producerId",c.envelope->>'correlationId' AS "correlationId",d.subscription_id AS "subscriptionId",d.consumer_id AS "consumerId",d.state,d.attempts,d.replay_count AS "replayCount",c.accepted_at AS "acceptedAt",c.clock_evidence AS "clockEvidence"
   FROM message_queue.delivery d JOIN message_queue.custody c ON c.transport_id=d.transport_id WHERE d.tenant_id=p_tenant AND (p_cursor IS NULL OR d.delivery_id>p_cursor::uuid) ORDER BY d.delivery_id LIMIT p_limit
  ) x;
 ELSIF p_kind='custody' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."transportId"),'[]'::jsonb) INTO items FROM (
   SELECT transport_id::text AS "transportId",producer_id AS "producerId",event_id AS "eventId",envelope->>'eventType' AS "eventType",envelope->>'correlationId' AS "correlationId",accepted_at AS "acceptedAt",clock_evidence AS "clockEvidence"
   FROM message_queue.custody WHERE tenant_id=p_tenant AND (p_cursor IS NULL OR transport_id>p_cursor::uuid) ORDER BY transport_id LIMIT p_limit
  ) x;
 ELSIF p_kind='controls' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."controlId"),'[]'::jsonb) INTO items FROM (
   SELECT control_id::text AS "controlId",action,target_id AS "targetId",policy_revision AS "policyRevision",occurred_at AS "occurredAt",clock_evidence AS "clockEvidence",audit_state AS "auditState"
   FROM message_queue.control_event WHERE tenant_id=p_tenant AND (p_cursor IS NULL OR control_id>p_cursor::uuid) ORDER BY control_id LIMIT p_limit
  ) x;
 ELSIF p_kind='subscriptions' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."subscriptionId"),'[]'::jsonb) INTO items FROM (
   SELECT subscription_id AS "subscriptionId",consumer_id AS "consumerId",producer_id AS "producerId",event_type AS "eventType",schema_version AS "schemaVersion",classification,revision,active FROM message_queue.subscription
   WHERE tenant_id=p_tenant AND (p_cursor IS NULL OR subscription_id>p_cursor) ORDER BY subscription_id LIMIT p_limit
  ) x;
 ELSIF p_kind='attempts' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."attemptId"),'[]'::jsonb) INTO items FROM (
   SELECT a.attempt_id::text AS "attemptId",a.delivery_id AS "deliveryId",a.ordinal,a.started_at AS "startedAt",a.finished_at AS "finishedAt",a.clock_evidence AS "clockEvidence",a.finish_evidence AS "finishEvidence",a.outcome FROM message_queue.attempt a JOIN message_queue.delivery d ON d.delivery_id=a.delivery_id
   WHERE d.tenant_id=p_tenant AND (p_cursor IS NULL OR a.attempt_id>p_cursor::uuid) ORDER BY a.attempt_id LIMIT p_limit
  ) x;
 ELSIF p_kind='administration' THEN
  SELECT jsonb_build_array(jsonb_build_object('targetId','dispatch','paused',coalesce(p.paused,false),'revision',coalesce(p.revision,0),'providerEvidence','not-observed')) INTO items
  FROM (SELECT 1) x LEFT JOIN message_queue.dispatch_policy p ON p.tenant_id=p_tenant;
 ELSIF p_kind='overview' THEN
  -- One statement snapshot: no count derived from a paginated history page.
  SELECT jsonb_build_array(jsonb_build_object(
   'custodyCount',(SELECT count(*)::text FROM message_queue.custody WHERE tenant_id=p_tenant),
   'activeSubscriptions',(SELECT count(*)::text FROM message_queue.subscription WHERE tenant_id=p_tenant AND active),
   'pendingAudit',(SELECT count(*)::text FROM message_queue.control_event WHERE tenant_id=p_tenant AND audit_state<>'accepted'),
   'deliveryCounts',(SELECT coalesce(jsonb_object_agg(state,n),'{}'::jsonb) FROM (SELECT state,count(*)::text AS n FROM message_queue.delivery WHERE tenant_id=p_tenant GROUP BY state) counts),
   'dispatchPaused',coalesce((SELECT paused FROM message_queue.dispatch_policy WHERE tenant_id=p_tenant),false),
   'providerEvidence','not-observed'
  )) INTO items;
 ELSIF p_kind='health' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO items FROM (SELECT state,count(*)::text AS count FROM message_queue.delivery WHERE tenant_id=p_tenant GROUP BY state ORDER BY state) x;
 ELSE RETURN NULL;
 END IF;
 RETURN items;
END $$;
REVOKE ALL ON FUNCTION message_queue.control(jsonb,jsonb),message_queue.history(text,text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION message_queue.control(jsonb,jsonb),message_queue.history(text,text,text,integer) TO nl_message_queue_runtime;
REVOKE ALL ON ALL TABLES IN SCHEMA message_queue FROM PUBLIC,nl_message_queue_runtime,nl_message_queue_diagnostic;
COMMIT;
