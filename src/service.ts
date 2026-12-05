import type {ClockPort,Envelope,QualifiedTime} from './index.ts';
import type {NativeExportRequest,ExportPermit} from './interrogation.ts';
import {validMessageQueuePolicy,type MessageQueuePolicy} from './policy.ts';
export type Lease = Readonly<{deliveryId:string;attemptId:string;tenantId:string;consumerId:string;subscriptionId:string;subscriptionRevision:number;transportId:string;leaseUntil:string}>;
export type Outcome = 'acknowledged'|'retry'|'unknown'|'quarantined';
export type Disposition = {state:'committed';outcome:Outcome}|{state:'refused'|'unknown'};
export type HistoryKind = 'deliveries'|'subscriptions'|'attempts'|'health'|'custody'|'controls'|'administration'|'overview';
export type Control = Readonly<{tenantId:string;actorId:string;requestId:string;targetId:string;reason:string;policyRevision:string} & (
 {action:'subscription-put';expectedRevision:number;consumerId:string;producerId:string;eventType:string;schemaVersion:number;classification:string} |
 {action:'subscription-revoke';expectedRevision:number} | {action:'dispatch-pause'|'dispatch-resume';expectedRevision:number} | {action:'replay'} |
 {action:'configuration-apply';expectedRevision:number;configurationRevision:string;settings:MessageQueuePolicy} |
 {action:'preservation-hold'|'preservation-release'|'payload-retire';expectedRevision:number})>;
export type ControlResult = {state:'committed';controlId:string;auditState:string}|{state:'refused'|'unknown';code?:string};
export type HistoryResult = {state:'available';items:readonly Record<string,unknown>[];observedAt:QualifiedTime;nextCursor:string|null;completeness:'page'|'aggregate'}|{state:'refused'|'unavailable'};
export interface DeliveryPort {
 lease(time:QualifiedTime):Promise<Lease|null>;
 disclose(lease:Lease,time:QualifiedTime):Promise<Envelope|null>;
 finish(lease:Lease,outcome:Outcome,time:QualifiedTime):Promise<Disposition>;
 control(request:Control,time:QualifiedTime):Promise<ControlResult>;
 history(tenantId:string,kind:HistoryKind,cursor:string|null,limit:number):Promise<readonly Record<string,unknown>[]|null>;
}
/** Opaque trusted host context; never bind this from browser JSON. */
export interface Authority<Context> {
 dispatch(context:Context,lease:Lease):Promise<boolean>;
 history(context:Context,tenantId:string,kind:HistoryKind):Promise<boolean>;
 /** Independent export policy, including actor, classification, purpose and durable Audit eligibility. Missing permit denies export. */
 exportHistory?(context:Context,tenantId:string,request:NativeExportRequest):Promise<ExportPermit|null>;
 /** Must verify actor, tenant, recent assurance, target, policy, approval and durable Audit recovery eligibility. */
 control(context:Context,request:Control):Promise<boolean>;
 /** Separate host-only permission and verified effective Configuration provenance. */
 configure?(context:Context,request:Extract<Control,{action:'configuration-apply'}>):Promise<boolean>;
 /** Separate, current Privacy/Legal authority; verify hold identity, legal constraints, disposal and Audit policy. */
 lifecycle?(context:Context,request:Extract<Control,{action:'preservation-hold'|'preservation-release'|'payload-retire'}>):Promise<boolean>;
}
export interface Consumer {
 /** Acknowledge only after independent durable intake; use producerId+tenantId+eventId as deduplication key. */
 receive(lease:Lease,envelope:Envelope):Promise<Outcome>;
}
export interface ConsumerResolver { resolve(lease:Lease):Promise<Consumer|null> }
export type WorkerResult = {state:'idle'|'held'|'unavailable'}|Disposition;
const qualified = (t:QualifiedTime|null):t is QualifiedTime => !!t && t.quality==='qualified' && typeof t.evidenceId==='string' && t.evidenceId.length>0 && Number.isFinite(Date.parse(t.instant));
const bounded = (s:unknown,max=512):s is string => typeof s==='string' && s.trim().length>0 && s.length<=max;
export function createMessageQueue<Context>(port:DeliveryPort,clock:ClockPort,authority:Authority<Context>,consumers:ConsumerResolver) {
 async function time():Promise<QualifiedTime|null>{try{const t=await clock.now();return qualified(t)?t:null}catch{return null}}
 return {
  async dispatchOne(context:Context):Promise<WorkerResult>{
   try {
    const start=await time();if(!start)return {state:'unavailable'};
    const lease=await port.lease(start);if(!lease)return {state:'idle'};
    if(!await authority.dispatch(context,lease))return {state:'held'};
    const consumer=await consumers.resolve(lease);if(!consumer)return {state:'held'};
    const current=await time();if(!current||!await authority.dispatch(context,lease))return {state:'held'};
    const envelope=await port.disclose(lease,current);if(!envelope||envelope.tenantId!==lease.tenantId)return {state:'held'};
    let outcome:Outcome;
    try {outcome=await consumer.receive(lease,envelope)}catch{outcome='unknown'}
    if(!(['acknowledged','retry','unknown','quarantined'] as const).includes(outcome))outcome='unknown';
    const finish=await time();if(!finish||!await authority.dispatch(context,lease))return {state:'unknown'};
    return await port.finish(lease,outcome,finish);
   } catch {return {state:'unavailable'}}
  },
  async history(context:Context,tenantId:string,kind:HistoryKind,cursor:string|null=null,limit=50):Promise<HistoryResult>{
   if(!bounded(tenantId)||!['deliveries','subscriptions','attempts','health','custody','controls','administration','overview'].includes(kind)||!Number.isInteger(limit)||limit<1||limit>100||(cursor!==null&&!bounded(cursor)))return {state:'refused'};
   try {
    if(!await authority.history(context,tenantId,kind))return {state:'refused'};
    const observedAt=await time();if(!observedAt)return {state:'unavailable'};
    const items=await port.history(tenantId,kind,cursor,limit);if(!items)return {state:'unavailable'};
    const key=kind==='deliveries'?'deliveryId':kind==='subscriptions'?'subscriptionId':kind==='custody'?'transportId':kind==='controls'?'controlId':'attemptId';
    const last=items.at(-1)?.[key];
    return {state:'available',items,observedAt,nextCursor:kind!=='health'&&kind!=='administration'&&kind!=='overview'&&items.length===limit&&typeof last==='string'?last:null,completeness:kind==='health'||kind==='administration'||kind==='overview'?'aggregate':'page'};
   } catch {return {state:'unavailable'}}
  },
  async control(context:Context,request:Control):Promise<ControlResult>{
   if(!request||!['subscription-put','subscription-revoke','replay','dispatch-pause','dispatch-resume','configuration-apply','preservation-hold','preservation-release','payload-retire'].includes(request.action)||![request.tenantId,request.actorId,request.requestId,request.targetId,request.policyRevision].every(v=>bounded(v))||!bounded(request.reason,2048))return {state:'refused'};
   if(request.action!=='replay'&&(!Number.isSafeInteger(request.expectedRevision)||request.expectedRevision<0))return {state:'refused'};
   if(request.action==='subscription-put'&&(![request.consumerId,request.producerId,request.eventType,request.classification].every(v=>bounded(v))||!Number.isInteger(request.schemaVersion)||request.schemaVersion<1))return {state:'refused'};
   if(request.action==='configuration-apply'&&(request.targetId!=='configuration'||!bounded(request.configurationRevision)||!validMessageQueuePolicy(request.settings)))return {state:'refused',code:'invalid-configuration'};
   if((request.action==='preservation-hold'||request.action==='preservation-release'||request.action==='payload-retire')&&!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(request.targetId))return {state:'refused'};
   try {
    if(!await authority.control(context,request))return {state:'refused'};
    if(request.action==='configuration-apply'&&!await authority.configure?.(context,request))return {state:'refused'};
    if((request.action==='preservation-hold'||request.action==='preservation-release'||request.action==='payload-retire')&&!await authority.lifecycle?.(context,request))return {state:'refused'};
    const now=await time();if(!now)return {state:'refused',code:'clock-unavailable'};
    return await port.control(request,now);
   }catch{return {state:'unknown'}}
  }
 };
}
