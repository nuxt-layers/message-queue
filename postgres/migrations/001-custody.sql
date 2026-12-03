-- Apply with nl_message_queue_migration; no bootstrap credential in application.
\set ON_ERROR_STOP on
BEGIN;
CREATE TABLE IF NOT EXISTS message_queue.subscription (
 tenant_id text NOT NULL, subscription_id text NOT NULL, consumer_id text NOT NULL,
 producer_id text NOT NULL, event_type text NOT NULL, schema_version integer NOT NULL CHECK(schema_version>0),
 classification text NOT NULL, revision bigint NOT NULL CHECK(revision>0),
 active boolean NOT NULL DEFAULT false,
 PRIMARY KEY(tenant_id,subscription_id)
);
CREATE TABLE IF NOT EXISTS message_queue.custody (
 transport_id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
 tenant_id text NOT NULL, producer_id text NOT NULL, event_id text NOT NULL,
 checkpoint text NOT NULL, commitment_evidence text NOT NULL,
 envelope jsonb NOT NULL, accepted_at timestamptz NOT NULL, clock_evidence text NOT NULL,
 UNIQUE(tenant_id,producer_id,event_id), UNIQUE(tenant_id,transport_id)
);
CREATE TABLE IF NOT EXISTS message_queue.delivery (
 delivery_id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
 tenant_id text NOT NULL, transport_id uuid NOT NULL, subscription_id text NOT NULL,
 subscription_revision bigint NOT NULL, consumer_id text NOT NULL,
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','leased','acknowledged','retry-wait','quarantined','unknown','revoked')),
 provider_message_id bigint UNIQUE,
 FOREIGN KEY(tenant_id,transport_id) REFERENCES message_queue.custody(tenant_id,transport_id),
 FOREIGN KEY(tenant_id,subscription_id) REFERENCES message_queue.subscription(tenant_id,subscription_id),
 UNIQUE(transport_id,subscription_id)
);
-- Runtime is a trusted workload; host authority validates source commitment, schema,
-- tenant and disclosure before this private adapter boundary. No browser access.
CREATE OR REPLACE FUNCTION message_queue.accept_committed(p_claim jsonb,p_time jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE e jsonb := p_claim->'event'; existing message_queue.custody%ROWTYPE;
 d record; mid bigint; fanout integer;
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
  IF existing.envelope IS DISTINCT FROM e OR existing.checkpoint IS DISTINCT FROM p_claim->>'checkpoint'
    OR existing.commitment_evidence IS DISTINCT FROM p_claim->>'commitmentEvidence' THEN
   RETURN jsonb_build_object('state','refused','code','identity-conflict');
  END IF;
 ELSE
  SELECT count(*) INTO fanout FROM message_queue.subscription s WHERE s.active AND s.tenant_id=e->>'tenantId' AND s.producer_id=e->>'producerId' AND s.event_type=e->>'eventType' AND s.schema_version=(e->>'schemaVersion')::integer AND s.classification=e->>'classification';
  -- Conservative fixed initial limits. Source remains pending on refusal; duplicate reconciliation precedes quotas.
  IF fanout>100 OR (SELECT count(*) FROM message_queue.custody WHERE tenant_id=e->>'tenantId')>=100000
   OR (SELECT count(*) FROM message_queue.delivery WHERE tenant_id=e->>'tenantId' AND state NOT IN ('acknowledged','revoked'))+fanout>10000 THEN
   RETURN jsonb_build_object('state','refused','code','backpressure');
  END IF;
  INSERT INTO message_queue.custody(tenant_id,producer_id,event_id,checkpoint,commitment_evidence,envelope,accepted_at,clock_evidence)
  VALUES(e->>'tenantId',e->>'producerId',e->>'eventId',p_claim->>'checkpoint',p_claim->>'commitmentEvidence',e,(p_time->>'instant')::timestamptz,p_time->>'evidenceId')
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
REVOKE ALL ON FUNCTION message_queue.accept_committed(jsonb,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION message_queue.accept_committed(jsonb,jsonb) TO nl_message_queue_runtime;
REVOKE ALL ON ALL TABLES IN SCHEMA message_queue FROM PUBLIC,nl_message_queue_runtime,nl_message_queue_diagnostic;
COMMIT;
