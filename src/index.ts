export type QualifiedTime = Readonly<{instant:string; evidenceId:string; quality:'qualified'}>;
export type Envelope = Readonly<{tenantId:string; producerId:string; eventId:string; eventType:string; schemaVersion:number; resourceId:string; resourceRevision:string; correlationId:string; causationId?:string; occurredAt:QualifiedTime; classification:string; payload:unknown}>;
export type Claim = Readonly<{checkpoint:string; commitmentEvidence:string; event:Envelope}>;
export type Accepted = Readonly<{state:'accepted'; eventId:string; transportId:string; checkpoint:string}>;
export type Custody = Accepted | Readonly<{state:'unknown'|'refused'; code:string}>;
export interface SourceOutbox { claim():Promise<Claim|null>; acknowledge(claim:Claim, receipt:Accepted):Promise<void> }
export interface CustodyPort { /** Return accepted only after durable commit or exact duplicate reconciliation. */ accept(claim:Claim, time:QualifiedTime):Promise<Custody> }
export interface IntakeAuthority { /** Verify trusted origin, commitment, schema and disclosure. */ permits(claim:Claim):Promise<boolean> }
export interface ClockPort { now():Promise<QualifiedTime|null> }
export type Result = Custody | {state:'empty'} | {state:'source-checkpoint-pending';receipt:Accepted};
const bounded = (v:unknown):v is string => typeof v==='string' && v.trim().length>0 && v.length<=512;
function qualified(t:QualifiedTime|null|undefined):t is QualifiedTime {
 return !!t && t.quality==='qualified' && bounded(t.evidenceId) && Number.isFinite(Date.parse(t.instant));
}
export async function handoff(source:SourceOutbox, store:CustodyPort, authority:IntakeAuthority, clock:ClockPort):Promise<Result>{
 let claim:Claim|null;
 try {claim=await source.claim()} catch {return {state:'unknown',code:'source-unavailable'}}
 if(!claim)return {state:'empty'};
 const e=claim.event;
 if(!e || ![claim.checkpoint,claim.commitmentEvidence,e.tenantId,e.producerId,e.eventId,e.eventType,e.resourceId,e.resourceRevision,e.correlationId,e.classification].every(bounded) || (e.causationId!==undefined&&!bounded(e.causationId)) || !Number.isSafeInteger(e.schemaVersion) || e.schemaVersion<1 || !qualified(e.occurredAt))return {state:'refused',code:'invalid-envelope'};
 try {if(!await authority.permits(claim))return {state:'refused',code:'intake-denied'}} catch {return {state:'refused',code:'authority-unavailable'}}
 let time:QualifiedTime|null;
 try {time=await clock.now()} catch {return {state:'refused',code:'clock-unavailable'}}
 if(!qualified(time))return {state:'refused',code:'clock-unavailable'};
 let receipt:Custody;
 try {receipt=await store.accept(claim,time)} catch {return {state:'unknown',code:'custody-unconfirmed'}}
 if(receipt.state!=='accepted')return receipt;
 if(receipt.eventId!==e.eventId || receipt.checkpoint!==claim.checkpoint || !bounded(receipt.transportId))return {state:'unknown',code:'receipt-mismatch'};
 try {await source.acknowledge(claim,receipt)} catch {return {state:'source-checkpoint-pending',receipt}}
 return receipt;
}
