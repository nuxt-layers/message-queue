import type {ClockPort,QualifiedTime} from './index.ts'
import type {Authority,HistoryKind,HistoryResult} from './service.ts'
import {validMessageQueuePolicy} from './policy.ts'
export type QueryKind=Exclude<HistoryKind,'health'>
export type QueryFilter={search?:string;state?:string}
export type NativeExportRequest={kind:QueryKind;format:'csv'|'json';scope:'page'|'matching'|'all';cursor?:string|null;filter?:QueryFilter}
export type ExportPermit={actorId:string;policyRevision:string}
export interface InterrogationPort{
 query(tenantId:string,kind:QueryKind,cursor:string|null,limit:number,search:string,state:string):Promise<readonly Record<string,unknown>[]|null>
 recordExport(record:Record<string,unknown>,time:QualifiedTime):Promise<{controlId:string;auditState:'pending'}|null>
}
export type ExportResult={state:'available';content:string;mediaType:string;filename:string;rowCount:number;controlId:string;auditState:'pending'}|{state:'refused'|'unavailable'|'too-large'}
const columns={
 subscriptions:['subscriptionId','consumerId','producerId','eventType','schemaVersion','classification','revision','active'],
 deliveries:['deliveryId','transportId','eventId','producerId','correlationId','subscriptionId','consumerId','state','attempts','replayCount','acceptedAt','clockEvidence'],
 attempts:['attemptId','deliveryId','ordinal','startedAt','finishedAt','clockEvidence','finishEvidence','outcome','configurationRevision'],
 custody:['transportId','producerId','eventId','eventType','correlationId','acceptedAt','clockEvidence','configurationRevision','lifecycleRevision','preserved','payloadRetiredAt','retirementClockEvidence'],
 controls:['controlId','action','targetId','policyRevision','occurredAt','clockEvidence','auditState'],
 administration:['targetId','paused','revision','providerEvidence','configurationRevision','configurationSourceRevision'],
 overview:['custodyCount','activeSubscriptions','pendingAudit','deliveryCounts','dispatchPaused','providerEvidence','configurationRevision','configurationSourceRevision','capacityLimits'],
} as const
const keys={subscriptions:'subscriptionId',deliveries:'deliveryId',attempts:'attemptId',custody:'transportId',controls:'controlId'} as const
const aggregate=(kind:QueryKind)=>kind==='overview'||kind==='administration'
const validKind=(kind:unknown):kind is QueryKind=>typeof kind==='string'&&Object.hasOwn(columns,kind)
const bounded=(value:unknown,max=512):value is string=>typeof value==='string'&&value.trim().length>0&&value.length<=max
function normalise(kind:QueryKind,filter:QueryFilter={},cursor:string|null=null){
 if(!filter||typeof filter!=='object'||Array.isArray(filter)||Object.keys(filter).some(k=>!['search','state'].includes(k)))return null
 const {search='',state=''}=filter
 if(typeof search!=='string'||search.length>256||typeof state!=='string'||(state!==''&&(kind!=='deliveries'||!['pending','leased','acknowledged','retry-wait','quarantined','unknown','revoked'].includes(state))))return null
 if(cursor!==null&&(!bounded(cursor)||(kind!=='subscriptions'&&!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(cursor))))return null
 if(aggregate(kind)&&(cursor!==null||search.trim()||state))return null
 return {search:search.trim(),state,cursor}
}
const qualified=(t:QualifiedTime|null):t is QualifiedTime=>!!t&&t.quality==='qualified'&&bounded(t.evidenceId)&&Number.isFinite(Date.parse(t.instant))
function project(kind:QueryKind,rows:readonly Record<string,unknown>[]){
 return rows.map(row=>Object.fromEntries(columns[kind].map(key=>{
  const value=row[key]
  if(key==='capacityLimits')return [key,validMessageQueuePolicy(value)?value:null]
  if(key==='deliveryCounts'&&value&&typeof value==='object'&&!Array.isArray(value)){
   return [key,Object.fromEntries(Object.entries(value).filter(([k,v])=>['pending','leased','acknowledged','retry-wait','quarantined','unknown','revoked'].includes(k)&&typeof v==='string'&&/^\d+$/.test(v)))]
  }
  return [key,value===null||typeof value==='string'||typeof value==='number'||typeof value==='boolean'?value:null]
 })))
}
const encoder=new TextEncoder()
async function digest(value:string){return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',encoder.encode(value))),v=>v.toString(16).padStart(2,'0')).join('')}
export function csvCell(value:unknown){
 let text=value===null||value===undefined?'':typeof value==='object'?JSON.stringify(value):String(value)
 if(typeof value==='string'&&(/^[\s\u0000-\u001f\u007f]*[=+@\-＝＋＠－]/u.test(text)||/^[\t\r\n]/.test(text)))text="'"+text
 return '"'+text.replaceAll('"','""')+'"'
}
function serialize(kind:QueryKind,format:'csv'|'json',metadata:Record<string,unknown>,rows:readonly Record<string,unknown>[]){
 if(format==='json')return JSON.stringify({metadata,items:rows},null,2)+'\n'
 const fields=columns[kind],meta=Object.keys(metadata)
 // A distinct metadata row preserves context even for zero matching records.
 return [['recordType',...meta.map(k=>'meta.'+k),...fields].map(csvCell).join(','),['metadata',...meta.map(k=>metadata[k]),...fields.map(()=>null)].map(csvCell).join(','),...rows.map(row=>['record',...meta.map(()=>null),...fields.map(k=>row[k])].map(csvCell).join(','))].join('\r\n')+'\r\n'
}
export function createInterrogation<Context>(port:InterrogationPort,clock:ClockPort,authority:Authority<Context>){
 async function now(){const t=await clock.now();return qualified(t)?t:null}
 return {
  async queryHistory(context:Context,tenantId:string,kind:QueryKind,cursor:string|null=null,filter:QueryFilter={},limit=50):Promise<HistoryResult>{
   if(!bounded(tenantId)||!validKind(kind)||!Number.isInteger(limit)||limit<1||limit>100)return {state:'refused'}
   const q=normalise(kind,filter,cursor);if(!q)return {state:'refused'}
   try{
    if(!await authority.history(context,tenantId,kind))return {state:'refused'}
    const observedAt=await now();if(!observedAt)return {state:'unavailable'}
    const rows=await port.query(tenantId,kind,q.cursor,limit+1,q.search,q.state);if(!rows)return {state:'unavailable'}
    const items=project(kind,rows.slice(0,limit))
    if(!await authority.history(context,tenantId,kind))return {state:'refused'}
    const key=keys[kind as keyof typeof keys]
    const last=key?items.at(-1)?.[key]:null
    return {state:'available',items,observedAt,nextCursor:!aggregate(kind)&&rows.length>limit&&typeof last==='string'?last:null,completeness:aggregate(kind)?'aggregate':'page'}
   }catch{return {state:'unavailable'}}
  },
  async exportHistory(context:Context,tenantId:string,request:NativeExportRequest):Promise<ExportResult>{
   if(!bounded(tenantId)||!request||!validKind(request.kind)||!['csv','json'].includes(request.format)||!['page','matching','all'].includes(request.scope)||Object.keys(request).some(k=>!['kind','format','scope','cursor','filter'].includes(k)))return {state:'refused'}
   const {kind,format,scope}=request
   if(scope!=='page'&&request.cursor!=null)return {state:'refused'}
   const q=normalise(kind,request.filter,request.cursor??null);if(!q||scope==='all'&&(q.search||q.state))return {state:'refused'}
   try{
    if(!authority.exportHistory||!await authority.history(context,tenantId,kind))return {state:'refused'}
    const permit=await authority.exportHistory(context,tenantId,request)
    if(!permit||!bounded(permit.actorId)||!bounded(permit.policyRevision))return {state:'refused'}
    const observedAt=await now();if(!observedAt)return {state:'unavailable'}
    const limit=scope==='page'?50:1000
    const found=await port.query(tenantId,kind,q.cursor,limit+1,q.search,q.state)
    if(!found)return {state:'unavailable'}
    if(scope!=='page'&&found.length>limit)return {state:'too-large'}
    const rows=project(kind,found.slice(0,limit))
    const metadata={schemaVersion:1,source:'message-queue',kind,scope,search:q.search,state:q.state,cursor:q.cursor,observedAt:observedAt.instant,clockEvidence:observedAt.evidenceId,consistency:'single-query-snapshot',completeness:scope==='page'?'page':'complete',hasMore:found.length>limit,rowCount:rows.length}
    const content=serialize(kind,format,metadata,rows)
    if(encoder.encode(content).byteLength>2*1024*1024)return {state:'too-large'}
    const fingerprint=await digest(content)
    const current=await authority.exportHistory(context,tenantId,request)
    if(!current||current.actorId!==permit.actorId||current.policyRevision!==permit.policyRevision||!await authority.history(context,tenantId,kind))return {state:'refused'}
    const releaseTime=await now();if(!releaseTime)return {state:'unavailable'}
    const receipt=await port.recordExport({tenantId,actorId:permit.actorId,policyRevision:permit.policyRevision,kind,format,scope,digest:fingerprint,rowCount:rows.length,filterDigest:await digest(JSON.stringify(q)),observedAt:observedAt.instant},releaseTime)
    if(!receipt||receipt.auditState!=='pending'||!bounded(receipt.controlId))return {state:'unavailable'}
    const final=await authority.exportHistory(context,tenantId,request)
    if(!final||final.actorId!==permit.actorId||final.policyRevision!==permit.policyRevision||!await authority.history(context,tenantId,kind))return {state:'refused'}
    return {state:'available',content,mediaType:format==='csv'?'text/csv;charset=utf-8':'application/json;charset=utf-8',filename:'message-queue-'+kind+'.'+format,rowCount:rows.length,controlId:receipt.controlId,auditState:'pending'}
   }catch{return {state:'unavailable'}}
  }
 }
}
