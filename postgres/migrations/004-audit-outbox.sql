\set ON_ERROR_STOP on
BEGIN;
ALTER TABLE message_queue.control_event ADD COLUMN IF NOT EXISTS audit_receipt_id text;
ALTER TABLE message_queue.control_event ADD COLUMN IF NOT EXISTS audit_observed_at timestamptz;
ALTER TABLE message_queue.control_event ADD COLUMN IF NOT EXISTS audit_clock_evidence text;
-- Source-owned durable control outbox. Repeated reads are intentional: Audit owns idempotent intake.
CREATE OR REPLACE FUNCTION message_queue.audit_pending(p_tenant text,p_limit integer)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."occurredAt",x."controlId"),'[]'::jsonb) FROM (
 SELECT control_id::text AS "controlId",tenant_id AS "tenantId",actor_id AS "actorId",action,target_id AS "targetId",reason,policy_revision AS "policyRevision",occurred_at AS "occurredAt",clock_evidence AS "clockEvidence"
 FROM message_queue.control_event WHERE tenant_id=p_tenant AND audit_state<>'accepted'
 AND p_limit BETWEEN 1 AND 100 ORDER BY occurred_at,control_id LIMIT greatest(0,least(100,coalesce(p_limit,0)))
 ) x
$$;
CREATE OR REPLACE FUNCTION message_queue.audit_receipt(p_tenant text,p_control uuid,p_state text,p_receipt text,p_time jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE c message_queue.control_event%ROWTYPE;
BEGIN
 IF p_state IS NULL OR p_state NOT IN ('pending','unknown','refused','accepted') OR p_time->>'quality' IS DISTINCT FROM 'qualified'
 OR nullif(p_time->>'evidenceId','') IS NULL OR nullif(p_time->>'instant','') IS NULL
 OR (p_state='accepted' AND (nullif(p_receipt,'') IS NULL OR length(p_receipt)>512)) THEN RETURN false; END IF;
 SELECT * INTO c FROM message_queue.control_event WHERE tenant_id=p_tenant AND control_id=p_control FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 IF c.audit_state='accepted' THEN RETURN p_state='accepted' AND c.audit_receipt_id=p_receipt; END IF;
 UPDATE message_queue.control_event SET audit_state=p_state,audit_receipt_id=CASE WHEN p_state='accepted' THEN p_receipt ELSE NULL END,
 audit_observed_at=(p_time->>'instant')::timestamptz,audit_clock_evidence=p_time->>'evidenceId' WHERE control_id=p_control;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION message_queue.audit_pending(text,integer),message_queue.audit_receipt(text,uuid,text,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION message_queue.audit_pending(text,integer),message_queue.audit_receipt(text,uuid,text,text,jsonb) TO nl_message_queue_runtime;
COMMIT;
