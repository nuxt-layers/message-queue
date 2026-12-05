import test from 'node:test';
import assert from 'node:assert/strict';
import {handoff} from '../src/index.ts';
const time={instant:'2026-12-03T09:00:00Z',evidenceId:'clock-1',quality:'qualified'};
const claim={checkpoint:'cp',commitmentEvidence:'commit',event:{tenantId:'t',producerId:'p',eventId:'e',eventType:'created',schemaVersion:1,resourceId:'r',resourceRevision:'1',correlationId:'c',occurredAt:time,classification:'internal',payload:{}}};
const receipt={state:'accepted',eventId:'e',transportId:'m',checkpoint:'cp'};
for(const [name,outcome,expected] of [['accepted',receipt,'accepted'],['uncertain',{state:'unknown',code:'timeout'},'unknown'],['refused',{state:'refused',code:'denied'},'refused'],['mismatch',{...receipt,checkpoint:'wrong'},'unknown']]){
 test(name,async()=>{let ack=0;const result=await handoff({claim:async()=>claim,acknowledge:async()=>{ack++}},{accept:async()=>outcome},{permits:async()=>true},{now:async()=>time});assert.equal(result.state,expected);assert.equal(ack,expected==='accepted'?1:0)});
}
test('authority denial',async()=>{assert.equal((await handoff({claim:async()=>claim,acknowledge:async()=>assert.fail()},{accept:async()=>assert.fail()},{permits:async()=>false},{now:async()=>time})).state,'refused')});
test('checkpoint failure',async()=>{assert.deepEqual(await handoff({claim:async()=>claim,acknowledge:async()=>{throw Error()}},{accept:async()=>receipt},{permits:async()=>true},{now:async()=>time}),{state:'source-checkpoint-pending',receipt})});
test('unqualified clock',async()=>{assert.equal((await handoff({claim:async()=>claim,acknowledge:async()=>assert.fail()},{accept:async()=>assert.fail()},{permits:async()=>true},{now:async()=>null})).state,'refused')});
test('store exception remains unknown',async()=>{assert.equal((await handoff({claim:async()=>claim,acknowledge:async()=>assert.fail()},{accept:async()=>{throw Error()}},{permits:async()=>true},{now:async()=>time})).state,'unknown')});
