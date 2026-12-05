import test from 'node:test'
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
import {createInterrogation,csvCell} from '../src/interrogation.ts'
const time={instant:'2026-12-05T01:00:00Z',quality:'qualified',evidenceId:'fixture-clock'}
const row={eventId:'event-1',transportId:'00000000-0000-0000-0000-000000000001',producerId:'=SUM(1,2)',eventType:'created',payload:{secret:'never export'},acceptedAt:time.instant}
const permit={actorId:'actor',policyRevision:'policy-v1'}
const request={kind:'custody',format:'json',scope:'matching',filter:{search:'event'}}
const make=(port={},auth={},clock={now:async()=>time})=>createInterrogation({query:async()=>[row],recordExport:async()=>({controlId:'evidence',auditState:'pending'}),...port},clock,{history:async()=>true,exportHistory:async()=>permit,...auth})
test('native export requires independently granted permission',async()=>{
 for(const auth of [{exportHistory:undefined},{exportHistory:async()=>null},{history:async()=>false}])assert.deepEqual(await make({query:async()=>assert.fail()},auth).exportHistory({},'t',request),{state:'refused'})
})
test('single query and durable release evidence precede JSON disclosure',async()=>{
 let evidence
 const service=make({query:async(...args)=>{assert.deepEqual(args,['t','custody',null,1001,'event','']);return [row]},recordExport:async(e)=>{evidence=e;return {controlId:'evidence',auditState:'pending'}}})
 const result=await service.exportHistory({},'t',request)
 assert.equal(result.state,'available')
 const file=JSON.parse(result.content)
 assert.equal(file.metadata.completeness,'complete');assert.equal(file.metadata.rowCount,1)
 assert.equal(file.items[0].producerId,row.producerId);assert.ok(!('payload' in file.items[0]))
 assert.equal(evidence.digest,createHash('sha256').update(result.content).digest('hex'))
 assert.equal(evidence.rowCount,1);assert.ok(!('search' in evidence));assert.equal(result.auditState,'pending')
})
test('CSV quotes fields and neutralises spreadsheet formula strings',async()=>{
 for(const value of ['=1+1','+1','-1','@SUM(1)','  =1','\t=1','＝1'])assert.ok(csvCell(value).startsWith('"\''))
 assert.equal(csvCell('a"b'),'"a""b"')
 const result=await make().exportHistory({},'t',{...request,format:'csv'})
 assert.equal(result.state,'available');assert.match(result.content,/"recordType","meta.schemaVersion"/);assert.ok(result.content.includes('"\'=SUM(1,2)"'));assert.ok(!result.content.includes('never export'))
})
test('oversized complete export refuses rather than silently truncating',async()=>{
 assert.deepEqual(await make({query:async()=>Array(1001).fill(row),recordExport:async()=>assert.fail()}).exportHistory({},'t',request),{state:'too-large'})
})
test('page export discloses continuation and uses exact cursor and filter',async()=>{
 const cursor='00000000-0000-0000-0000-000000000002'
 const result=await make({query:async(...args)=>{assert.deepEqual(args,['t','custody',cursor,51,'event','']);return Array(51).fill(row)}}).exportHistory({},'t',{...request,scope:'page',cursor})
 assert.equal(result.state,'available');const file=JSON.parse(result.content);assert.equal(file.items.length,50);assert.equal(file.metadata.hasMore,true);assert.equal(file.metadata.completeness,'page')
})
test('failed evidence, stale authority and missing Clock prevent release',async()=>{
 assert.equal((await make({recordExport:async()=>null}).exportHistory({},'t',request)).state,'unavailable')
 let checks=0
 assert.equal((await make({recordExport:async()=>assert.fail()},{exportHistory:async()=>++checks===1?permit:null}).exportHistory({},'t',request)).state,'refused')
 assert.equal((await make({query:async()=>assert.fail()},{},{now:async()=>null}).exportHistory({},'t',request)).state,'unavailable')
})
test('query filters before pagination, returns exact continuation and redacts',async()=>{
 const q=make({query:async(...args)=>{assert.deepEqual(args,['t','custody',null,2,'event','']);return [row,{...row,transportId:'00000000-0000-0000-0000-000000000002'}]}})
 const result=await q.queryHistory({},'t','custody',null,{search:'event'},1)
 assert.equal(result.state,'available');assert.equal(result.items.length,1);assert.equal(result.nextCursor,row.transportId);assert.ok(!('payload' in result.items[0]))
})
test('invalid filters, cross-scope cursors and injected request fields refused',async()=>{
 const service=make({query:async()=>assert.fail()})
 for(const invalid of [{...request,tenantId:'foreign'},{...request,scope:'all'},{...request,cursor:'bad'},{...request,filter:{state:'pending'}}])assert.equal((await service.exportHistory({},'t',invalid)).state,'refused')
})
