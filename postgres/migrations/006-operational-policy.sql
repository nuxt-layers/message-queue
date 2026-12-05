\set ON_ERROR_STOP on
BEGIN;
-- Conservative defaults preserve the accepted transport behaviour. Configuration is a trusted host
-- supplied, explicitly applied snapshot; it does not transfer Configuration's authority to MQ.
CREATE TABLE IF NOT EXISTS message_queue.operational_policy (
 tenant_id text PRIMARY KEY, revision bigint NOT NULL CHECK(revision>0),
 source_revision text NOT NULL, settings jsonb NOT NULL, applied_at timestamptz NOT NULL,
 clock_evidence text NOT NULL
);
ALTER TABLE message_queue.custody ADD COLUMN IF NOT EXISTS configuration_revision bigint NOT NULL DEFAULT 0;
ALTER TABLE message_queue.custody ADD COLUMN IF NOT EXISTS lifecycle_revision bigint NOT NULL DEFAULT 0;
ALTER TABLE message_queue.custody ADD COLUMN IF NOT EXISTS preserved boolean NOT NULL DEFAULT false;
ALTER TABLE message_queue.custody ADD COLUMN IF NOT EXISTS retired_at timestamptz;
ALTER TABLE message_queue.custody ADD COLUMN IF NOT EXISTS retired_evidence text;
ALTER TABLE message_queue.custody ADD COLUMN IF NOT EXISTS retired_envelope_digest text;
ALTER TABLE message_queue.attempt ADD COLUMN IF NOT EXISTS configuration_revision bigint NOT NULL DEFAULT 0;
ALTER TABLE message_queue.attempt ADD COLUMN IF NOT EXISTS retry_settings jsonb NOT NULL DEFAULT '{"maxClaimBytes":262144,"maxFanout":100,"maxActiveDeliveries":10000,"maxCustody":100000,"maxAttempts":5,"maxReplays":3,"retryBaseSeconds":5,"retryMaxSeconds":300,"retentionDays":0}'::jsonb;
CREATE OR REPLACE FUNCTION message_queue.default_policy()
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT '{"maxClaimBytes":262144,"maxFanout":100,"maxActiveDeliveries":10000,"maxCustody":100000,"maxAttempts":5,"maxReplays":3,"retryBaseSeconds":5,"retryMaxSeconds":300,"retentionDays":0}'::jsonb
$$;
CREATE OR REPLACE FUNCTION message_queue.valid_policy(p_settings jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF jsonb_typeof(p_settings) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(p_settings))<>9
 OR jsonb_typeof(p_settings->'maxClaimBytes') IS DISTINCT FROM 'number' OR (p_settings->>'maxClaimBytes') !~ '^[0-9]{1,6}$' OR (p_settings->>'maxClaimBytes')::integer NOT BETWEEN 1024 AND 262144
 OR jsonb_typeof(p_settings->'maxFanout') IS DISTINCT FROM 'number' OR (p_settings->>'maxFanout') !~ '^[0-9]{1,6}$' OR (p_settings->>'maxFanout')::integer NOT BETWEEN 1 AND 100
 OR jsonb_typeof(p_settings->'maxActiveDeliveries') IS DISTINCT FROM 'number' OR (p_settings->>'maxActiveDeliveries') !~ '^[0-9]{1,6}$' OR (p_settings->>'maxActiveDeliveries')::integer NOT BETWEEN 1 AND 10000
 OR jsonb_typeof(p_settings->'maxCustody') IS DISTINCT FROM 'number' OR (p_settings->>'maxCustody') !~ '^[0-9]{1,6}$' OR (p_settings->>'maxCustody')::integer NOT BETWEEN 1 AND 100000
 OR jsonb_typeof(p_settings->'maxAttempts') IS DISTINCT FROM 'number' OR (p_settings->>'maxAttempts') !~ '^[0-9]{1,6}$' OR (p_settings->>'maxAttempts')::integer NOT BETWEEN 1 AND 5
 OR jsonb_typeof(p_settings->'maxReplays') IS DISTINCT FROM 'number' OR (p_settings->>'maxReplays') !~ '^[0-9]{1,6}$' OR (p_settings->>'maxReplays')::integer NOT BETWEEN 0 AND 3
 OR jsonb_typeof(p_settings->'retryBaseSeconds') IS DISTINCT FROM 'number' OR (p_settings->>'retryBaseSeconds') !~ '^[0-9]{1,6}$' OR (p_settings->>'retryBaseSeconds')::integer NOT BETWEEN 1 AND 60
 OR jsonb_typeof(p_settings->'retryMaxSeconds') IS DISTINCT FROM 'number' OR (p_settings->>'retryMaxSeconds') !~ '^[0-9]{1,6}$' OR (p_settings->>'retryMaxSeconds')::integer NOT BETWEEN 1 AND 300
 OR jsonb_typeof(p_settings->'retentionDays') IS DISTINCT FROM 'number' OR (p_settings->>'retentionDays') !~ '^[0-9]{1,6}$' OR (p_settings->>'retentionDays')::integer NOT BETWEEN 0 AND 36500
 OR (p_settings->>'retryBaseSeconds')::integer>(p_settings->>'retryMaxSeconds')::integer THEN RETURN false; END IF;
 RETURN true;
EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN RETURN false;
END $$;
CREATE OR REPLACE FUNCTION message_queue.effective_policy(p_tenant text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT jsonb_build_object('revision',coalesce(p.revision,0),'sourceRevision',coalesce(p.source_revision,'built-in-development-defaults'),'settings',coalesce(p.settings,message_queue.default_policy()))
 FROM (SELECT 1) x LEFT JOIN message_queue.operational_policy p ON p.tenant_id=p_tenant
$$;
-- A scoped read-only observation, not an active probe, worker heartbeat, backup proof or SLA.
CREATE OR REPLACE FUNCTION message_queue.provider_observation(p_tenant text)
RETURNS text LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_extension WHERE extname='pgmq') THEN RETURN 'unavailable'; END IF;
 PERFORM 1 FROM pgmq.q_nl_message_queue_delivery LIMIT 1;
 IF EXISTS (
  SELECT 1 FROM message_queue.delivery d LEFT JOIN pgmq.q_nl_message_queue_delivery q ON q.msg_id=d.provider_message_id
  WHERE d.tenant_id=p_tenant AND (
    (d.state IN ('pending','leased','retry-wait','unknown') AND
      (q.msg_id IS NULL OR q.message->>'deliveryId' IS DISTINCT FROM d.delivery_id::text))
    OR (d.state IN ('acknowledged','revoked','quarantined') AND d.provider_message_id IS NOT NULL)
  )
 ) THEN RETURN 'degraded'; END IF;
 RETURN 'pointer-check-passed';
EXCEPTION WHEN OTHERS THEN RETURN 'unavailable';
END $$;

CREATE OR REPLACE FUNCTION message_queue.accept_committed(p_claim jsonb,p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE e jsonb := p_claim->'event'; existing message_queue.custody%ROWTYPE;
 d record; mid bigint; fanout integer; policy jsonb; settings jsonb;
BEGIN
 IF jsonb_typeof(e) IS DISTINCT FROM 'object'
 OR p_time->>'quality' IS DISTINCT FROM 'qualified'
 OR nullif(p_time->>'evidenceId','') IS NULL
 OR nullif(p_time->>'instant','') IS NULL
 OR nullif(p_claim->>'checkpoint','') IS NULL
 OR nullif(p_claim->>'commitmentEvidence','') IS NULL
 OR nullif(e->>'tenantId','') IS NULL
 OR nullif(e->>'producerId','') IS NULL
 OR nullif(e->>'eventId','') IS NULL
 OR nullif(e->>'eventType','') IS NULL
 OR nullif(e->>'classification','') IS NULL
 OR nullif(e->>'resourceId','') IS NULL
 OR nullif(e->>'resourceRevision','') IS NULL
 OR nullif(e->>'correlationId','') IS NULL
 OR e->'occurredAt'->>'quality' IS DISTINCT FROM 'qualified'
 OR nullif(e->'occurredAt'->>'evidenceId','') IS NULL
 OR nullif(e->'occurredAt'->>'instant','') IS NULL
 OR NOT (e ? 'payload')
 OR jsonb_typeof(e->'schemaVersion') IS DISTINCT FROM 'number'
 OR (e->>'schemaVersion')::integer < 1
 OR octet_length(p_claim::text)>262144 THEN
 RETURN jsonb_build_object('state','refused','code','invalid-envelope');
 END IF;
 -- Bound concurrency for the initial single-DB provider; never block on a consumer callback.
 PERFORM pg_advisory_xact_lock(174302,1);
 LOCK TABLE message_queue.subscription IN SHARE MODE;
 SELECT * INTO existing FROM message_queue.custody
 WHERE tenant_id=e->>'tenantId' AND producer_id=e->>'producerId' AND event_id=e->>'eventId';
 IF FOUND THEN
  IF (CASE WHEN existing.retired_at IS NOT NULL THEN existing.retired_envelope_digest IS DISTINCT FROM encode(sha256(convert_to(e::text,'UTF8')),'hex') ELSE existing.envelope IS DISTINCT FROM e END) OR existing.checkpoint IS DISTINCT FROM p_claim->>'checkpoint'
    OR existing.commitment_evidence IS DISTINCT FROM p_claim->>'commitmentEvidence' THEN
   RETURN jsonb_build_object('state','refused','code','identity-conflict');
  END IF;
 ELSE
  policy:=message_queue.effective_policy(e->>'tenantId'); settings:=policy->'settings';
  IF octet_length(p_claim::text)>(settings->>'maxClaimBytes')::integer THEN RETURN jsonb_build_object('state','refused','code','invalid-envelope'); END IF;
  SELECT count(*) INTO fanout FROM message_queue.subscription s WHERE s.active AND s.tenant_id=e->>'tenantId' AND s.producer_id=e->>'producerId' AND s.event_type=e->>'eventType' AND s.schema_version=(e->>'schemaVersion')::integer AND s.classification=e->>'classification';
  -- Conservative fixed initial limits. Source remains pending on refusal; duplicate reconciliation precedes quotas.
  IF fanout>(settings->>'maxFanout')::integer OR (SELECT count(*) FROM message_queue.custody WHERE tenant_id=e->>'tenantId')>=(settings->>'maxCustody')::integer
   OR (SELECT count(*) FROM message_queue.delivery WHERE tenant_id=e->>'tenantId' AND state NOT IN ('acknowledged','revoked'))+fanout>(settings->>'maxActiveDeliveries')::integer THEN
   RETURN jsonb_build_object('state','refused','code','backpressure');
  END IF;
  INSERT INTO message_queue.custody(tenant_id,producer_id,event_id,checkpoint,commitment_evidence,envelope,accepted_at,clock_evidence,configuration_revision)
  VALUES(e->>'tenantId',e->>'producerId',e->>'eventId',p_claim->>'checkpoint',p_claim->>'commitmentEvidence',e,(p_time->>'instant')::timestamptz,p_time->>'evidenceId',(policy->>'revision')::bigint)
  RETURNING * INTO existing;
  FOR d IN
   INSERT INTO message_queue.delivery(tenant_id,transport_id,subscription_id,subscription_revision,consumer_id)
   SELECT s.tenant_id,existing.transport_id,s.subscription_id,s.revision,s.consumer_id
   FROM message_queue.subscription s WHERE s.active AND s.tenant_id=existing.tenant_id
    AND s.producer_id=existing.producer_id AND s.event_type=e->>'eventType'
    AND s.schema_version=(e->>'schemaVersion')::integer AND s.classification=e->>'classification'
   RETURNING delivery_id
  LOOP
   SELECT * INTO STRICT mid FROM pgmq.send('nl_message_queue_delivery',jsonb_build_object('deliveryId',d.delivery_id),NULL::jsonb,pg_catalog.clock_timestamp());
   UPDATE message_queue.delivery SET provider_message_id=mid WHERE delivery_id=d.delivery_id;
  END LOOP;
 END IF;
 RETURN jsonb_build_object('state','accepted','eventId',existing.event_id,'transportId',existing.transport_id,'checkpoint',existing.checkpoint);
END $$;

CREATE OR REPLACE FUNCTION message_queue.lease_next(p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE q record; d message_queue.delivery%ROWTYPE; s message_queue.subscription%ROWTYPE;
 now_at timestamptz; evidence text; aid uuid; policy jsonb; settings jsonb;
BEGIN
 IF p_time->>'quality' IS DISTINCT FROM 'qualified' OR nullif(p_time->>'evidenceId','') IS NULL OR nullif(p_time->>'instant','') IS NULL THEN RETURN NULL; END IF;
 now_at:=(p_time->>'instant')::timestamptz; evidence:=p_time->>'evidenceId';
 PERFORM pg_advisory_xact_lock(174302,1);
 LOCK TABLE message_queue.subscription IN SHARE MODE;
 SELECT * INTO q FROM pgmq.read('nl_message_queue_delivery',30,1,'{}'::jsonb) LIMIT 1;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO d FROM message_queue.delivery WHERE provider_message_id=q.msg_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unreconciled transport pointer'; END IF;
 IF q.message->>'deliveryId' IS DISTINCT FROM d.delivery_id::text THEN RAISE EXCEPTION 'Transport pointer mismatch'; END IF;
 IF d.state='leased' AND d.lease_until>now_at THEN RETURN NULL; END IF;
 IF d.state='leased' THEN
  UPDATE message_queue.attempt SET outcome='unknown',finished_at=now_at,finish_evidence=evidence WHERE attempt_id=d.attempt_id AND outcome='leased';
 END IF;
 IF EXISTS(SELECT 1 FROM message_queue.dispatch_policy p WHERE p.tenant_id=d.tenant_id AND p.paused) THEN
  IF d.state='leased' THEN UPDATE message_queue.delivery SET state='unknown',attempt_id=NULL,lease_until=NULL WHERE delivery_id=d.delivery_id; END IF;
  RETURN NULL;
 END IF;
 SELECT * INTO s FROM message_queue.subscription WHERE tenant_id=d.tenant_id AND subscription_id=d.subscription_id;
 IF NOT FOUND OR NOT s.active OR s.revision<>d.subscription_revision OR s.consumer_id<>d.consumer_id THEN
  IF NOT pgmq.delete('nl_message_queue_delivery',q.msg_id) THEN RAISE EXCEPTION 'Transport delete unconfirmed'; END IF;
  UPDATE message_queue.delivery SET state='revoked',provider_message_id=NULL,lease_until=NULL,attempt_id=NULL WHERE delivery_id=d.delivery_id;
  RETURN NULL;
 END IF;
 IF d.state NOT IN ('pending','retry-wait','leased','unknown') THEN RAISE EXCEPTION 'Unexpected transport state'; END IF;
 policy:=message_queue.effective_policy(d.tenant_id); settings:=policy->'settings';
 IF d.cycle_attempts>=(settings->>'maxAttempts')::integer THEN
  IF NOT pgmq.delete('nl_message_queue_delivery',q.msg_id) THEN RAISE EXCEPTION 'Transport delete unconfirmed'; END IF;
  UPDATE message_queue.delivery SET state='quarantined',provider_message_id=NULL,lease_until=NULL,attempt_id=NULL WHERE delivery_id=d.delivery_id;
  RETURN NULL;
 END IF;
 aid:=gen_random_uuid();
 INSERT INTO message_queue.attempt(attempt_id,delivery_id,ordinal,started_at,clock_evidence,configuration_revision,retry_settings) VALUES(aid,d.delivery_id,d.attempts+1,now_at,evidence,(policy->>'revision')::bigint,settings);
 UPDATE message_queue.delivery SET state='leased',attempts=attempts+1,cycle_attempts=cycle_attempts+1,attempt_id=aid,lease_until=now_at+interval '30 seconds' WHERE delivery_id=d.delivery_id;
 RETURN jsonb_build_object('deliveryId',d.delivery_id,'attemptId',aid,'tenantId',d.tenant_id,'consumerId',d.consumer_id,'subscriptionId',d.subscription_id,'subscriptionRevision',d.subscription_revision,'transportId',d.transport_id,'leaseUntil',now_at+interval '30 seconds');
END $$;

CREATE OR REPLACE FUNCTION message_queue.disclose(p_delivery uuid,p_attempt uuid,p_time jsonb)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
 SELECT c.envelope FROM message_queue.delivery d JOIN message_queue.custody c ON c.transport_id=d.transport_id
 JOIN message_queue.subscription s ON s.tenant_id=d.tenant_id AND s.subscription_id=d.subscription_id
 WHERE c.retired_at IS NULL AND d.delivery_id=p_delivery AND d.attempt_id=p_attempt AND d.state='leased'
 AND p_time->>'quality'='qualified' AND nullif(p_time->>'evidenceId','') IS NOT NULL
 AND d.lease_until>(p_time->>'instant')::timestamptz
 AND NOT EXISTS(SELECT 1 FROM message_queue.dispatch_policy p WHERE p.tenant_id=d.tenant_id AND p.paused) AND s.active AND s.revision=d.subscription_revision AND s.consumer_id=d.consumer_id
$$;

CREATE OR REPLACE FUNCTION message_queue.finish_attempt(p_delivery uuid,p_attempt uuid,p_tenant text,p_consumer text,p_outcome text,p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE d message_queue.delivery%ROWTYPE; now_at timestamptz; evidence text; next_id bigint; next_state text; prior text; settings jsonb;
BEGIN
 IF p_outcome IS NULL OR p_outcome NOT IN ('acknowledged','retry','unknown','quarantined') OR p_time->>'quality' IS DISTINCT FROM 'qualified'
 OR nullif(p_time->>'evidenceId','') IS NULL OR nullif(p_time->>'instant','') IS NULL THEN RETURN jsonb_build_object('state','refused'); END IF;
 now_at:=(p_time->>'instant')::timestamptz; evidence:=p_time->>'evidenceId';
 PERFORM pg_advisory_xact_lock(174302,1);
 LOCK TABLE message_queue.subscription IN SHARE MODE;
 SELECT * INTO d FROM message_queue.delivery WHERE delivery_id=p_delivery AND tenant_id=p_tenant AND consumer_id=p_consumer FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','refused'); END IF;
 IF NOT EXISTS(SELECT 1 FROM message_queue.subscription s WHERE s.tenant_id=d.tenant_id AND s.subscription_id=d.subscription_id AND s.active AND s.revision=d.subscription_revision AND s.consumer_id=d.consumer_id) THEN RETURN jsonb_build_object('state','refused'); END IF;
 SELECT outcome,retry_settings INTO prior,settings FROM message_queue.attempt WHERE attempt_id=p_attempt AND delivery_id=p_delivery;
 IF prior=p_outcome AND prior<>'leased' THEN RETURN jsonb_build_object('state','committed','outcome',prior); END IF;
 IF d.state<>'leased' OR d.attempt_id IS DISTINCT FROM p_attempt OR d.lease_until<=now_at THEN RETURN jsonb_build_object('state','unknown'); END IF;
 IF NOT pgmq.delete('nl_message_queue_delivery',d.provider_message_id) THEN RAISE EXCEPTION 'Transport deletion unconfirmed'; END IF;
 next_state:=CASE WHEN p_outcome='acknowledged' THEN 'acknowledged' WHEN p_outcome='quarantined' OR d.cycle_attempts>=(settings->>'maxAttempts')::integer THEN 'quarantined' WHEN p_outcome='unknown' THEN 'unknown' ELSE 'retry-wait' END;
 IF next_state IN ('retry-wait','unknown') THEN
  SELECT * INTO STRICT next_id FROM pgmq.send('nl_message_queue_delivery',jsonb_build_object('deliveryId',d.delivery_id),NULL::jsonb,clock_timestamp()+make_interval(secs=>least((settings->>'retryMaxSeconds')::integer,(settings->>'retryBaseSeconds')::integer*power(2,d.cycle_attempts-1)) + random()*3));
 END IF;
 UPDATE message_queue.attempt SET outcome=p_outcome,finished_at=now_at,finish_evidence=evidence WHERE attempt_id=p_attempt;
 UPDATE message_queue.delivery SET state=next_state,provider_message_id=next_id,attempt_id=NULL,lease_until=NULL WHERE delivery_id=p_delivery;
 RETURN jsonb_build_object('state','committed','outcome',p_outcome);
END $$;

CREATE OR REPLACE FUNCTION message_queue.control(p_request jsonb,p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE tenant text:=p_request->>'tenantId'; action_name text:=p_request->>'action'; target text:=p_request->>'targetId';
 req text:=p_request->>'requestId'; now_at timestamptz; prior message_queue.control_event%ROWTYPE;
 d message_queue.delivery%ROWTYPE; s message_queue.subscription%ROWTYPE; mid bigint; cid uuid; revision bigint;
 custody_row message_queue.custody%ROWTYPE; policy jsonb; settings jsonb; audit_reason text;
BEGIN
 IF p_time->>'quality' IS DISTINCT FROM 'qualified' OR nullif(p_time->>'evidenceId','') IS NULL OR nullif(p_time->>'instant','') IS NULL
 OR nullif(tenant,'') IS NULL OR nullif(target,'') IS NULL OR nullif(req,'') IS NULL
 OR nullif(p_request->>'actorId','') IS NULL OR nullif(p_request->>'reason','') IS NULL OR nullif(p_request->>'policyRevision','') IS NULL
 OR action_name IS NULL OR action_name NOT IN ('subscription-put','subscription-revoke','replay','dispatch-pause','dispatch-resume','configuration-apply','preservation-hold','preservation-release','payload-retire')
 OR octet_length(p_request::text)>16384 THEN RETURN jsonb_build_object('state','refused'); END IF;
 now_at:=(p_time->>'instant')::timestamptz; audit_reason:=p_request->>'reason';
 PERFORM pg_advisory_xact_lock(174302,1);
 SELECT * INTO prior FROM message_queue.control_event WHERE tenant_id=tenant AND request_id=req;
 IF FOUND THEN
  IF prior.request_body IS DISTINCT FROM p_request THEN RETURN jsonb_build_object('state','refused','code','request-conflict'); END IF;
  RETURN jsonb_build_object('state','committed','controlId',prior.control_id,'auditState',prior.audit_state);
 END IF;
 IF action_name='configuration-apply' THEN
  IF target IS DISTINCT FROM 'configuration' OR nullif(p_request->>'configurationRevision','') IS NULL
   OR length(p_request->>'configurationRevision')>512 OR NOT message_queue.valid_policy(p_request->'settings') THEN
   RETURN jsonb_build_object('state','refused','code','invalid-configuration'); END IF;
  policy:=message_queue.effective_policy(tenant);
  revision:=(policy->>'revision')::bigint;
  IF p_request->>'expectedRevision' IS DISTINCT FROM revision::text THEN RETURN jsonb_build_object('state','refused','code','revision-conflict'); END IF;
  INSERT INTO message_queue.operational_policy(tenant_id,revision,source_revision,settings,applied_at,clock_evidence)
  VALUES(tenant,revision+1,p_request->>'configurationRevision',p_request->'settings',now_at,p_time->>'evidenceId')
  ON CONFLICT(tenant_id) DO UPDATE SET revision=excluded.revision,source_revision=excluded.source_revision,settings=excluded.settings,applied_at=excluded.applied_at,clock_evidence=excluded.clock_evidence;
  audit_reason:=jsonb_build_object('reason',audit_reason,'configurationRevision',p_request->>'configurationRevision','appliedRevision',revision+1,'settingsDigest',encode(sha256(convert_to((p_request->'settings')::text,'UTF8')),'hex'))::text;
 ELSIF action_name IN ('preservation-hold','preservation-release','payload-retire') THEN
  SELECT * INTO custody_row FROM message_queue.custody WHERE tenant_id=tenant AND transport_id=target::uuid FOR UPDATE;
  IF NOT FOUND OR p_request->>'expectedRevision' IS DISTINCT FROM custody_row.lifecycle_revision::text THEN RETURN jsonb_build_object('state','refused','code','revision-conflict'); END IF;
  IF action_name='preservation-hold' THEN
   IF custody_row.preserved THEN RETURN jsonb_build_object('state','refused','code','already-preserved'); END IF;
   UPDATE message_queue.custody SET preserved=true,lifecycle_revision=lifecycle_revision+1 WHERE transport_id=custody_row.transport_id;
  ELSIF action_name='preservation-release' THEN
   IF NOT custody_row.preserved THEN RETURN jsonb_build_object('state','refused','code','not-preserved'); END IF;
   UPDATE message_queue.custody SET preserved=false,lifecycle_revision=lifecycle_revision+1 WHERE transport_id=custody_row.transport_id;
  ELSE
   policy:=message_queue.effective_policy(tenant); settings:=policy->'settings';
   IF custody_row.preserved OR custody_row.retired_at IS NOT NULL OR (settings->>'retentionDays')::integer=0
    OR now_at<custody_row.accepted_at+make_interval(days=>(settings->>'retentionDays')::integer)
    OR EXISTS(SELECT 1 FROM message_queue.delivery x WHERE x.transport_id=custody_row.transport_id AND (x.state NOT IN ('acknowledged','revoked') OR x.provider_message_id IS NOT NULL))
   THEN RETURN jsonb_build_object('state','refused','code','retirement-ineligible'); END IF;
   -- Retire payload only, retaining idempotency identity and minimal transport evidence.
   UPDATE message_queue.custody SET retired_envelope_digest=encode(sha256(convert_to(envelope::text,'UTF8')),'hex'),
    envelope=envelope-'payload',retired_at=now_at,retired_evidence=p_time->>'evidenceId',lifecycle_revision=lifecycle_revision+1
    WHERE transport_id=custody_row.transport_id;
  END IF;
  audit_reason:=jsonb_build_object('reason',audit_reason,'lifecycleRevision',custody_row.lifecycle_revision+1,'configurationRevision',message_queue.effective_policy(tenant)->>'revision')::text;
 ELSIF action_name IN ('subscription-put','subscription-revoke') THEN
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
  IF NOT FOUND OR d.state<>'quarantined' OR d.replay_count>=((message_queue.effective_policy(tenant)->'settings')->>'maxReplays')::integer OR d.provider_message_id IS NOT NULL THEN RETURN jsonb_build_object('state','refused'); END IF;
  IF NOT EXISTS(SELECT 1 FROM message_queue.subscription x WHERE x.tenant_id=d.tenant_id AND x.subscription_id=d.subscription_id AND x.active AND x.revision=d.subscription_revision AND x.consumer_id=d.consumer_id) THEN RETURN jsonb_build_object('state','refused','code','subscription-changed'); END IF;
  SELECT * INTO STRICT mid FROM pgmq.send('nl_message_queue_delivery',jsonb_build_object('deliveryId',d.delivery_id),NULL::jsonb,clock_timestamp());
  UPDATE message_queue.delivery SET state='pending',cycle_attempts=0,replay_count=replay_count+1,provider_message_id=mid WHERE delivery_id=d.delivery_id;
 END IF;
 INSERT INTO message_queue.control_event(tenant_id,actor_id,action,target_id,reason,policy_revision,occurred_at,clock_evidence,request_id,request_body)
 VALUES(tenant,p_request->>'actorId',action_name,target,audit_reason,p_request->>'policyRevision',now_at,p_time->>'evidenceId',req,p_request)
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
   SELECT transport_id::text AS "transportId",producer_id AS "producerId",event_id AS "eventId",envelope->>'eventType' AS "eventType",envelope->>'correlationId' AS "correlationId",accepted_at AS "acceptedAt",clock_evidence AS "clockEvidence",configuration_revision AS "configurationRevision",lifecycle_revision AS "lifecycleRevision",preserved,retired_at AS "payloadRetiredAt",retired_evidence AS "retirementClockEvidence"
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
   SELECT a.attempt_id::text AS "attemptId",a.delivery_id AS "deliveryId",a.ordinal,a.started_at AS "startedAt",a.finished_at AS "finishedAt",a.clock_evidence AS "clockEvidence",a.finish_evidence AS "finishEvidence",a.configuration_revision AS "configurationRevision",a.outcome FROM message_queue.attempt a JOIN message_queue.delivery d ON d.delivery_id=a.delivery_id
   WHERE d.tenant_id=p_tenant AND (p_cursor IS NULL OR a.attempt_id>p_cursor::uuid) ORDER BY a.attempt_id LIMIT p_limit
  ) x;
 ELSIF p_kind='administration' THEN
  SELECT jsonb_build_array(jsonb_build_object('targetId','dispatch','paused',coalesce(p.paused,false),'revision',coalesce(p.revision,0),'providerEvidence',message_queue.provider_observation(p_tenant),'configurationRevision',message_queue.effective_policy(p_tenant)->>'revision','configurationSourceRevision',message_queue.effective_policy(p_tenant)->>'sourceRevision')) INTO items
  FROM (SELECT 1) x LEFT JOIN message_queue.dispatch_policy p ON p.tenant_id=p_tenant;
 ELSIF p_kind='overview' THEN
  -- One statement snapshot: no count derived from a paginated history page.
  SELECT jsonb_build_array(jsonb_build_object(
   'custodyCount',(SELECT count(*)::text FROM message_queue.custody WHERE tenant_id=p_tenant),
   'activeSubscriptions',(SELECT count(*)::text FROM message_queue.subscription WHERE tenant_id=p_tenant AND active),
   'pendingAudit',(SELECT count(*)::text FROM message_queue.control_event WHERE tenant_id=p_tenant AND audit_state<>'accepted'),
   'deliveryCounts',(SELECT coalesce(jsonb_object_agg(state,n),'{}'::jsonb) FROM (SELECT state,count(*)::text AS n FROM message_queue.delivery WHERE tenant_id=p_tenant GROUP BY state) counts),
   'capacityLimits',message_queue.effective_policy(p_tenant)->'settings',
   'dispatchPaused',coalesce((SELECT paused FROM message_queue.dispatch_policy WHERE tenant_id=p_tenant),false),
   'providerEvidence',message_queue.provider_observation(p_tenant),'configurationRevision',message_queue.effective_policy(p_tenant)->>'revision','configurationSourceRevision',message_queue.effective_policy(p_tenant)->>'sourceRevision'
  )) INTO items;
 ELSIF p_kind='health' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO items FROM (SELECT state,count(*)::text AS count FROM message_queue.delivery WHERE tenant_id=p_tenant GROUP BY state ORDER BY state) x;
 ELSE RETURN NULL;
 END IF;
 RETURN items;
END $$;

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
   SELECT x.* FROM (SELECT transport_id::text AS "transportId",producer_id AS "producerId",event_id AS "eventId",envelope->>'eventType' AS "eventType",envelope->>'correlationId' AS "correlationId",accepted_at AS "acceptedAt",clock_evidence AS "clockEvidence",configuration_revision AS "configurationRevision",lifecycle_revision AS "lifecycleRevision",preserved,retired_at AS "payloadRetiredAt",retired_evidence AS "retirementClockEvidence"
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
   SELECT x.* FROM (SELECT a.attempt_id::text AS "attemptId",a.delivery_id AS "deliveryId",a.ordinal,a.started_at AS "startedAt",a.finished_at AS "finishedAt",a.clock_evidence AS "clockEvidence",a.finish_evidence AS "finishEvidence",a.configuration_revision AS "configurationRevision",a.outcome FROM message_queue.attempt a JOIN message_queue.delivery d ON d.delivery_id=a.delivery_id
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
REVOKE ALL ON FUNCTION message_queue.default_policy(),message_queue.valid_policy(jsonb),message_queue.effective_policy(text),message_queue.provider_observation(text) FROM PUBLIC,nl_message_queue_runtime,nl_message_queue_diagnostic;
REVOKE ALL ON ALL TABLES IN SCHEMA message_queue FROM PUBLIC,nl_message_queue_runtime,nl_message_queue_diagnostic;
COMMIT;
