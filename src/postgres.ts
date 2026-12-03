import type {Claim,Custody,CustodyPort,QualifiedTime} from './index.ts';
/** Host supplies a scoped runtime connection, not a migration/bootstrap identity.
 * query must use autocommit: a result from an uncommitted outer transaction is NOT custody.
 */
export interface RuntimeSql {
 query(sql:string, values:readonly unknown[]):Promise<{rows:readonly {receipt:unknown}[]}>;
}
export function postgresCustody(sql:RuntimeSql):CustodyPort {
 return {async accept(claim:Claim,time:QualifiedTime):Promise<Custody>{
  try {
   const result=await sql.query('SELECT message_queue.accept_committed($1::jsonb,$2::jsonb) AS receipt',[JSON.stringify(claim),JSON.stringify(time)]);
   const receipt=result.rows[0]?.receipt;
   if(typeof receipt!=='object'||receipt===null)return {state:'unknown',code:'invalid-provider-receipt'};
   const r=receipt as Record<string,unknown>;
   if(r.state==='accepted'&&typeof r.transportId==='string'&&r.eventId===claim.event.eventId&&r.checkpoint===claim.checkpoint)
    return {state:'accepted',transportId:r.transportId,eventId:claim.event.eventId,checkpoint:claim.checkpoint};
   if(r.state==='refused'&&(r.code==='invalid-envelope'||r.code==='identity-conflict'||r.code==='backpressure'))return {state:'refused',code:r.code};
   return {state:'unknown',code:'invalid-provider-receipt'};
  } catch {return {state:'unknown',code:'custody-unconfirmed'}}
 }};
}
