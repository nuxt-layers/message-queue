-- Owner migration. The trusted MQ worker is the only holder of runtime credentials.
\set ON_ERROR_STOP on
BEGIN;
ALTER TABLE message_queue.delivery ADD COLUMN IF NOT EXISTS attempts integer NOT NULL DEFAULT 0;
ALTER TABLE message_queue.delivery ADD COLUMN IF NOT EXISTS cycle_attempts integer NOT NULL DEFAULT 0;
ALTER TABLE message_queue.delivery ADD COLUMN IF NOT EXISTS lease_until timestamptz;
ALTER TABLE message_queue.delivery ADD COLUMN IF NOT EXISTS attempt_id uuid;
ALTER TABLE message_queue.delivery ADD COLUMN IF NOT EXISTS replay_count integer NOT NULL DEFAULT 0;
CREATE TABLE IF NOT EXISTS message_queue.dispatch_policy (
 tenant_id text PRIMARY KEY, paused boolean NOT NULL DEFAULT false, revision bigint NOT NULL CHECK(revision>0)
);
CREATE TABLE IF NOT EXISTS message_queue.attempt (
 attempt_id uuid PRIMARY KEY, delivery_id uuid NOT NULL REFERENCES message_queue.delivery(delivery_id),
 ordinal integer NOT NULL, started_at timestamptz NOT NULL, clock_evidence text NOT NULL,
 finished_at timestamptz, finish_evidence text, outcome text NOT NULL DEFAULT 'leased',
 UNIQUE(delivery_id,ordinal)
);
CREATE TABLE IF NOT EXISTS message_queue.control_event (
 control_id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(), tenant_id text NOT NULL,
 actor_id text NOT NULL, action text NOT NULL, target_id text NOT NULL, reason text NOT NULL,
 policy_revision text NOT NULL, occurred_at timestamptz NOT NULL, clock_evidence text NOT NULL,
 audit_state text NOT NULL DEFAULT 'pending' CHECK(audit_state IN ('pending','accepted','unknown','refused'))
);
CREATE INDEX IF NOT EXISTS mq_delivery_scope ON message_queue.delivery(tenant_id,state,delivery_id);
CREATE INDEX IF NOT EXISTS mq_custody_history ON message_queue.custody(tenant_id,accepted_at DESC,transport_id);
-- Qualified time supplied by trusted host; PGMQ's physical visibility clock is only an adapter mechanism.
CREATE OR REPLACE FUNCTION message_queue.lease_next(p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE q record; d message_queue.delivery%ROWTYPE; s message_queue.subscription%ROWTYPE;
 now_at timestamptz; evidence text; aid uuid;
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
 IF d.cycle_attempts>=5 THEN
  IF NOT pgmq.delete('nl_message_queue_delivery',q.msg_id) THEN RAISE EXCEPTION 'Transport delete unconfirmed'; END IF;
  UPDATE message_queue.delivery SET state='quarantined',provider_message_id=NULL,lease_until=NULL,attempt_id=NULL WHERE delivery_id=d.delivery_id;
  RETURN NULL;
 END IF;
 aid:=gen_random_uuid();
 INSERT INTO message_queue.attempt(attempt_id,delivery_id,ordinal,started_at,clock_evidence) VALUES(aid,d.delivery_id,d.attempts+1,now_at,evidence);
 UPDATE message_queue.delivery SET state='leased',attempts=attempts+1,cycle_attempts=cycle_attempts+1,attempt_id=aid,lease_until=now_at+interval '30 seconds' WHERE delivery_id=d.delivery_id;
 RETURN jsonb_build_object('deliveryId',d.delivery_id,'attemptId',aid,'tenantId',d.tenant_id,'consumerId',d.consumer_id,'subscriptionId',d.subscription_id,'subscriptionRevision',d.subscription_revision,'transportId',d.transport_id,'leaseUntil',now_at+interval '30 seconds');
END $$;
-- Recheck current subscription at disclosure. The worker must first obtain fresh external authority.
CREATE OR REPLACE FUNCTION message_queue.disclose(p_delivery uuid,p_attempt uuid,p_time jsonb)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
 SELECT c.envelope FROM message_queue.delivery d JOIN message_queue.custody c ON c.transport_id=d.transport_id
 JOIN message_queue.subscription s ON s.tenant_id=d.tenant_id AND s.subscription_id=d.subscription_id
 WHERE d.delivery_id=p_delivery AND d.attempt_id=p_attempt AND d.state='leased'
 AND p_time->>'quality'='qualified' AND nullif(p_time->>'evidenceId','') IS NOT NULL
 AND d.lease_until>(p_time->>'instant')::timestamptz
 AND NOT EXISTS(SELECT 1 FROM message_queue.dispatch_policy p WHERE p.tenant_id=d.tenant_id AND p.paused) AND s.active AND s.revision=d.subscription_revision AND s.consumer_id=d.consumer_id
$$;
CREATE OR REPLACE FUNCTION message_queue.finish_attempt(p_delivery uuid,p_attempt uuid,p_tenant text,p_consumer text,p_outcome text,p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE d message_queue.delivery%ROWTYPE; now_at timestamptz; evidence text; next_id bigint; next_state text; prior text;
BEGIN
 IF p_outcome IS NULL OR p_outcome NOT IN ('acknowledged','retry','unknown','quarantined') OR p_time->>'quality' IS DISTINCT FROM 'qualified'
 OR nullif(p_time->>'evidenceId','') IS NULL OR nullif(p_time->>'instant','') IS NULL THEN RETURN jsonb_build_object('state','refused'); END IF;
 now_at:=(p_time->>'instant')::timestamptz; evidence:=p_time->>'evidenceId';
 PERFORM pg_advisory_xact_lock(174302,1);
 LOCK TABLE message_queue.subscription IN SHARE MODE;
 SELECT * INTO d FROM message_queue.delivery WHERE delivery_id=p_delivery AND tenant_id=p_tenant AND consumer_id=p_consumer FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','refused'); END IF;
 IF NOT EXISTS(SELECT 1 FROM message_queue.subscription s WHERE s.tenant_id=d.tenant_id AND s.subscription_id=d.subscription_id AND s.active AND s.revision=d.subscription_revision AND s.consumer_id=d.consumer_id) THEN RETURN jsonb_build_object('state','refused'); END IF;
 SELECT outcome INTO prior FROM message_queue.attempt WHERE attempt_id=p_attempt AND delivery_id=p_delivery;
 IF prior=p_outcome AND prior<>'leased' THEN RETURN jsonb_build_object('state','committed','outcome',prior); END IF;
 IF d.state<>'leased' OR d.attempt_id IS DISTINCT FROM p_attempt OR d.lease_until<=now_at THEN RETURN jsonb_build_object('state','unknown'); END IF;
 IF NOT pgmq.delete('nl_message_queue_delivery',d.provider_message_id) THEN RAISE EXCEPTION 'Transport deletion unconfirmed'; END IF;
 next_state:=CASE WHEN p_outcome='acknowledged' THEN 'acknowledged' WHEN p_outcome='quarantined' OR d.cycle_attempts>=5 THEN 'quarantined' WHEN p_outcome='unknown' THEN 'unknown' ELSE 'retry-wait' END;
 IF next_state IN ('retry-wait','unknown') THEN
  SELECT * INTO STRICT next_id FROM pgmq.send('nl_message_queue_delivery',jsonb_build_object('deliveryId',d.delivery_id),NULL::jsonb,clock_timestamp()+make_interval(secs=>least(300,5*power(2,d.cycle_attempts-1)) + random()*3));
 END IF;
 UPDATE message_queue.attempt SET outcome=p_outcome,finished_at=now_at,finish_evidence=evidence WHERE attempt_id=p_attempt;
 UPDATE message_queue.delivery SET state=next_state,provider_message_id=next_id,attempt_id=NULL,lease_until=NULL WHERE delivery_id=p_delivery;
 RETURN jsonb_build_object('state','committed','outcome',p_outcome);
END $$;
REVOKE ALL ON FUNCTION message_queue.lease_next(jsonb),message_queue.disclose(uuid,uuid,jsonb),message_queue.finish_attempt(uuid,uuid,text,text,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION message_queue.lease_next(jsonb),message_queue.disclose(uuid,uuid,jsonb),message_queue.finish_attempt(uuid,uuid,text,text,text,jsonb) TO nl_message_queue_runtime;
REVOKE ALL ON ALL TABLES IN SCHEMA message_queue FROM PUBLIC,nl_message_queue_runtime,nl_message_queue_diagnostic;
COMMIT;
