import type {Accepted,Claim,SourceOutbox} from './index.ts';
/** The producer owns this port and all tables. Claim may return the same item after a crash.
 * Implement insert together with source business mutation in the producer transaction.
 * Checkpoint must be conditional on the claimed version and durable custody receipt.
 */
export interface ProducerOutboxStore {
 claimCommitted():Promise<Claim|null>;
 checkpoint(claim:Claim,receipt:Accepted):Promise<void>;
}
export function sourceOutbox(store:ProducerOutboxStore):SourceOutbox {
 return {claim:()=>store.claimCommitted(),acknowledge:async(claim,receipt)=>{
  if(receipt.eventId!==claim.event.eventId||receipt.checkpoint!==claim.checkpoint)throw new Error('Custody mismatch');
  await store.checkpoint(claim,receipt);
 }};
}
/** Consumer transaction owns both deduplication and intake effect. A duplicate is a successful intake only
 * when the same immutable event has previously committed. Conflicting content must be refused.
 */
export interface ConsumerIntakeStore<T> {
 commitOnce(identity:{tenantId:string;producerId:string;eventId:string},event:T):Promise<'committed'|'duplicate'|'conflict'>;
}
