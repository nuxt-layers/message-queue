-- Infrastructure operator only, AFTER provisioning message_queue database owner.
-- One private transport queue; runtime cannot select arbitrary PGMQ queues.
\set ON_ERROR_STOP on
BEGIN;
SELECT pgmq.create('nl_message_queue_delivery')
WHERE NOT EXISTS (SELECT 1 FROM pgmq.list_queues() WHERE queue_name='nl_message_queue_delivery');
GRANT USAGE ON SCHEMA pgmq TO nl_message_queue_migration;
GRANT EXECUTE ON FUNCTION pgmq.send(text,jsonb,jsonb,timestamptz),
 pgmq.format_table_name(text,text), pgmq.read(text,integer,integer,jsonb),
 pgmq.delete(text,bigint) TO nl_message_queue_migration;
GRANT SELECT,INSERT,UPDATE,DELETE ON pgmq.q_nl_message_queue_delivery TO nl_message_queue_migration;
GRANT USAGE,SELECT ON SEQUENCE pgmq.q_nl_message_queue_delivery_msg_id_seq TO nl_message_queue_migration;
COMMIT;
