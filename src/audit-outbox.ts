import type {ClockPort,QualifiedTime} from './index.ts';
import type {RuntimeSql} from './postgres.ts';
export type ControlEvidence = Readonly<{controlId:string;tenantId:string;actorId:string;action:string;targetId:string;reason:string;policyRevision:string;occurredAt:string;clockEvidence:string}>;
export type AuditReceipt = {state:'accepted';receiptId:string}|{state:'pending'|'unknown'|'refused'};
export interface AuditIntake { accept(evidence:ControlEvidence):Promise<AuditReceipt> }
export interface AuditOutbox {
 pending(tenantId:string,limit:number):Promise<readonly ControlEvidence[]>;
 checkpoint(tenantId:string,controlId:string,receipt:AuditReceipt,time:QualifiedTime):Promise<boolean>;
}
export function postgresAuditOutbox(sql:RuntimeSql):AuditOutbox {
 return {
  async pending(tenantId,limit){
   const r=await sql.query('SELECT message_queue.audit_pending($1,$2) AS receipt',[tenantId,limit]);
   const items=r.rows[0]?.receipt;
   if(!Array.isArray(items)||items.some(x=>!x||x.tenantId!==tenantId||typeof x.controlId!=='string'))throw new Error('Invalid control evidence');
   return items as ControlEvidence[];
  },
  async checkpoint(tenantId,controlId,receipt,time){
   const r=await sql.query('SELECT message_queue.audit_receipt($1,$2::uuid,$3,$4,$5::jsonb) AS receipt',[tenantId,controlId,receipt.state,receipt.state==='accepted'?receipt.receiptId:null,JSON.stringify(time)]);
   return r.rows[0]?.receipt===true;
  }
 };
}
/** Optional Audit cooperation. Never invent an Audit receipt or release pending evidence on outage. */
export async function relayControlEvidence<Context>(context:Context,tenantId:string,authority:(context:Context,tenantId:string)=>Promise<boolean>,outbox:AuditOutbox,audit:AuditIntake,clock:ClockPort,limit=20){
 if(!tenantId||!Number.isInteger(limit)||limit<1||limit>100)return {state:'refused' as const};
 try{
  if(!await authority(context,tenantId))return {state:'refused' as const};
  const items=await outbox.pending(tenantId,limit);
  let accepted=0,pending=0;
  for(const item of items){
   if(item.tenantId!==tenantId||!await authority(context,tenantId))return {state:'held' as const,accepted,pending};
   let receipt:AuditReceipt;
   try{receipt=await audit.accept(item)}catch{receipt={state:'unknown'}}
   if(receipt.state==='accepted'&&(!receipt.receiptId||receipt.receiptId.length>512))receipt={state:'unknown'};
   const time=await clock.now();
   if(!time||time.quality!=='qualified'||!time.evidenceId||!Number.isFinite(Date.parse(time.instant)))return {state:'held' as const,accepted,pending};
   if(await outbox.checkpoint(tenantId,item.controlId,receipt,time)&&receipt.state==='accepted')accepted++;else pending++;
  }
  return {state:'observed' as const,accepted,pending};
 }catch{return {state:'unavailable' as const}}
}
