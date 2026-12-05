import test from 'node:test';
import assert from 'node:assert/strict';
import {postgresCustody} from '../src/postgres.ts';
const claim={checkpoint:'cp',commitmentEvidence:'commit',event:{eventId:'e'}};
const time={instant:'2026-12-03T09:00:00Z',evidenceId:'clock',quality:'qualified'};
test('parameterised custody call and matching receipt',async()=>{
 const receipt={state:'accepted',eventId:'e',checkpoint:'cp',transportId:'m'};
 const port=postgresCustody({async query(sql,values){assert.equal(sql,'SELECT message_queue.accept_committed($1::jsonb,$2::jsonb) AS receipt');assert.deepEqual(values,[JSON.stringify(claim),JSON.stringify(time)]);return {rows:[{receipt}]} }});
 assert.deepEqual(await port.accept(claim,time),receipt);
});
for(const [name,receipt,state] of [['conflict',{state:'refused',code:'identity-conflict'},'refused'],['mismatch',{state:'accepted',eventId:'other',checkpoint:'cp',transportId:'m'},'unknown'],['missing',null,'unknown']])test(name,async()=>{assert.equal((await postgresCustody({query:async()=>({rows:[{receipt}]})}).accept(claim,time)).state,state)});
test('connection loss is unknown',async()=>{assert.equal((await postgresCustody({query:async()=>{throw Error()}}).accept(claim,time)).state,'unknown')});
