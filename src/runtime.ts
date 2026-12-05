import type {ClockPort,IntakeAuthority,SourceOutbox} from './index.ts';
import {handoff} from './index.ts';
import {postgresCustody,type RuntimeSql} from './postgres.ts';
import {createInterrogation} from './interrogation.ts';
import {postgresDelivery,postgresInterrogation} from './postgres-delivery.ts';
import {createMessageQueue,type Authority,type ConsumerResolver} from './service.ts';
import {postgresAuditOutbox} from './audit-outbox.ts';
export type * from './service.ts';
export * from './policy.ts';
export type * from './interrogation.ts';
export type * from './index.ts';
export type {RuntimeSql} from './postgres.ts';
export {sourceOutbox} from './outbox.ts';
export {relayControlEvidence} from './audit-outbox.ts';
export function composeMessageQueue<Context>(options:{sql:RuntimeSql;clock:ClockPort;intake: (context:Context)=>IntakeAuthority;authority:Authority<Context>;consumers:ConsumerResolver}){
 const {sql,clock,intake,authority,consumers}=options;
 const custody=postgresCustody(sql);
 return {
  ...createMessageQueue(postgresDelivery(sql),clock,authority,consumers),
  ...createInterrogation(postgresInterrogation(sql),clock,authority),
  handoff:(context:Context,source:SourceOutbox)=>handoff(source,custody,intake(context),clock),
  // Worker only: compose the authorised Audit relay; never expose SQL or this port through HTTP.
  auditOutbox:postgresAuditOutbox(sql)
 };
}
