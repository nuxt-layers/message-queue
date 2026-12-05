import type {InterrogationPort} from './interrogation.ts';
import type {RuntimeSql} from './postgres.ts';
import type {Envelope,QualifiedTime} from './index.ts';
import type {Control,ControlResult,DeliveryPort,Disposition,HistoryKind,Lease,Outcome} from './service.ts';
const record=(v:unknown):v is Record<string,unknown>=>typeof v==='object'&&v!==null&&!Array.isArray(v);
const leaseFields=['deliveryId','attemptId','tenantId','consumerId','subscriptionId','transportId','leaseUntil'] as const;
export function postgresDelivery(sql:RuntimeSql):DeliveryPort {
 async function query(statement:string,values:readonly unknown[]):Promise<unknown>{
  const result=await sql.query(statement,values);
  if(result.rows.length!==1)throw new Error('Unexpected transport receipt');
  return result.rows[0]?.receipt;
 }
 return {
  async lease(time:QualifiedTime):Promise<Lease|null>{
   const v=await query('SELECT message_queue.lease_next($1::jsonb) AS receipt',[JSON.stringify(time)]);
   if(v===null)return null;
   if(!record(v)||!leaseFields.every(k=>typeof v[k]==='string'&&v[k])||!Number.isSafeInteger(v.subscriptionRevision))throw new Error('Invalid lease');
   return v as unknown as Lease;
  },
  async disclose(lease:Lease,time:QualifiedTime):Promise<Envelope|null>{
   const v=await query('SELECT message_queue.disclose($1::uuid,$2::uuid,$3::jsonb) AS receipt',[lease.deliveryId,lease.attemptId,JSON.stringify(time)]);
   if(v===null)return null;
   if(!record(v)||v.tenantId!==lease.tenantId||typeof v.eventId!=='string')throw new Error('Invalid delivery envelope');
   return v as unknown as Envelope;
  },
  async finish(lease:Lease,outcome:Outcome,time:QualifiedTime):Promise<Disposition>{
   try{
    const v=await query('SELECT message_queue.finish_attempt($1::uuid,$2::uuid,$3,$4,$5,$6::jsonb) AS receipt',[lease.deliveryId,lease.attemptId,lease.tenantId,lease.consumerId,outcome,JSON.stringify(time)]);
    if(record(v)&&v.state==='committed'&&v.outcome===outcome)return {state:'committed',outcome};
    if(record(v)&&v.state==='refused')return {state:'refused'};
   }catch{/* No proof of committed result. */}
   return {state:'unknown'};
  },
  async control(request:Control,time:QualifiedTime):Promise<ControlResult>{
   try{
    const v=await query('SELECT message_queue.control($1::jsonb,$2::jsonb) AS receipt',[JSON.stringify(request),JSON.stringify(time)]);
    if(record(v)&&v.state==='committed'&&typeof v.controlId==='string'&&typeof v.auditState==='string')return {state:'committed',controlId:v.controlId,auditState:v.auditState};
    if(record(v)&&v.state==='refused')return {state:'refused',code:typeof v.code==='string'?v.code:undefined};
   }catch{/* No proof of committed result. */}
   return {state:'unknown'};
  },
  async history(tenantId:string,kind:HistoryKind,cursor:string|null,limit:number){
   const v=await query('SELECT message_queue.history($1,$2,$3,$4) AS receipt',[tenantId,kind,cursor,limit]);
   if(v===null)return null;
   if(!Array.isArray(v)||!v.every(record))throw new Error('Invalid history page');
   return v;
  }
 };
}

export function postgresInterrogation(sql:RuntimeSql):InterrogationPort {
 return {
  async query(tenantId,kind,cursor,limit,search,state){
   const r=await sql.query('SELECT message_queue.query_history($1,$2,$3,$4,$5,$6) AS receipt',[tenantId,kind,cursor,limit,search,state]);
   const v=r.rows.length===1?r.rows[0]?.receipt:null;
   return Array.isArray(v)&&v.every(record)?v:null;
  },
  async recordExport(evidence,time){
   const r=await sql.query('SELECT message_queue.record_export($1::jsonb,$2::jsonb) AS receipt',[JSON.stringify(evidence),JSON.stringify(time)]);
   const v=r.rows.length===1?r.rows[0]?.receipt:null;
   return record(v)&&typeof v.controlId==='string'&&v.auditState==='pending'?{controlId:v.controlId,auditState:'pending'}:null;
  }
 };
}
