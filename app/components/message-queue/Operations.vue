<script setup lang="ts">
import { computed, ref, onMounted } from 'vue'
type Kind = 'health' | 'subscriptions' | 'deliveries' | 'attempts' | 'custody' | 'controls' | 'administration'
type Item = Record<string, unknown>
const props = defineProps<{
 load: (kind: Kind, cursor: string | null) => Promise<{state:string; items?:readonly Item[]; observedAt?:{instant:string}; nextCursor?:string|null}>
 replay?: (deliveryId:string, reason:string, requestId:string) => Promise<{state:string; auditState?:string}>
 control?: (request:Record<string,unknown>) => Promise<{state:string; auditState?:string}>
}>()
const kind = ref<Kind>('health')
const rows = ref<readonly Item[]>([])
const next = ref<string|null>(null)
const observed = ref('')
const status = ref('Not loaded')
const busy = ref(false)
const selection = ref('')
const reason = ref('')
const confirmed = ref(false)
const requestId = ref('')
const controlRequest = ref<Record<string,unknown>|null>(null)
const controlLabel = ref('')
const subscriptionEditor = ref(false)
const draft = ref({subscriptionId:'',consumerId:'',producerId:'',eventType:'',schemaVersion:1,classification:'',expectedRevision:0})
const kinds: {id:Kind;label:string}[] = [{id:'health',label:'Dashboard'},{id:'subscriptions',label:'Subscriptions'},{id:'deliveries',label:'Deliveries and recovery'},{id:'attempts',label:'Attempt history'},{id:'custody',label:'Custody history'},{id:'controls',label:'Control evidence'},{id:'administration',label:'Administration'}]
const columns: Record<Kind,string[]> = {health:['state','count'],subscriptions:['subscriptionId','consumerId','producerId','eventType','schemaVersion','classification','revision','active'],deliveries:['deliveryId','eventId','consumerId','state','attempts','replayCount','acceptedAt'],attempts:['attemptId','deliveryId','ordinal','outcome','startedAt','finishedAt'],custody:['transportId','eventId','producerId','correlationId','acceptedAt'],controls:['controlId','action','targetId','occurredAt','auditState'],administration:['targetId','paused','revision','providerEvidence']}
const keys = computed(()=>columns[kind.value])
const field = (v:unknown) => v===null||v===undefined?'—':typeof v==='string'||typeof v==='number'||typeof v==='boolean'?String(v):'—'
async function load(cursor:string|null=null) {
 if(busy.value)return
 busy.value=true;status.value='Loading';rows.value=[];next.value=null;observed.value=''
 try {
  const r=await props.load(kind.value,cursor)
  if(r.state!=='available'){status.value=r.state==='refused'?'Access denied':'Transport information unavailable';return}
  rows.value=r.items??[];next.value=r.nextCursor??null;observed.value=r.observedAt?.instant??''
  status.value=rows.value.length?'Page loaded':'No records in this scope'
 }catch{status.value='Transport information unavailable'}finally{busy.value=false}
}
function choose(k:Kind){kind.value=k;selection.value='';controlRequest.value=null;subscriptionEditor.value=false;reason.value='';confirmed.value=false;void load()}
onMounted(()=>{void load()})
function prepare(id:string){controlRequest.value=null;selection.value=id;reason.value='';confirmed.value=false;requestId.value=globalThis.crypto.randomUUID()}
function editSubscription(item?:Item){
 selection.value='';subscriptionEditor.value=true
 draft.value=item?{subscriptionId:field(item.subscriptionId),consumerId:field(item.consumerId),producerId:field(item.producerId),eventType:field(item.eventType),schemaVersion:Number(item.schemaVersion),classification:field(item.classification),expectedRevision:Number(item.revision)}:{subscriptionId:'',consumerId:'',producerId:'',eventType:'',schemaVersion:1,classification:'',expectedRevision:0}
}
function reviewSubscription(){
 const {subscriptionId,...details}=draft.value
 if(!subscriptionId.trim()||!details.consumerId.trim()||!details.producerId.trim()||!details.eventType.trim()||!details.classification.trim()||!Number.isInteger(details.schemaVersion)||details.schemaVersion<1)return
 prepare(subscriptionId);controlLabel.value='subscription registration or change';controlRequest.value={action:'subscription-put',targetId:subscriptionId,...details};subscriptionEditor.value=false
}
function prepareControl(item:Item){
 const action=kind.value==='administration'?(item.paused?'dispatch-resume':'dispatch-pause'):'subscription-revoke'
 const targetId=kind.value==='administration'?'dispatch':field(item.subscriptionId)
 prepare(targetId);controlLabel.value=action;controlRequest.value={action,targetId,expectedRevision:item.revision}
}
async function replay(){
 if((controlRequest.value?!props.control:!props.replay)||!confirmed.value||!selection.value||!reason.value.trim()||busy.value)return
 busy.value=true
 try{const result=controlRequest.value?await props.control!({...controlRequest.value,reason:reason.value,requestId:requestId.value}):await props.replay!(selection.value,reason.value,requestId.value);status.value=result.state==='committed'?'Control committed; Audit: '+(result.auditState??'unknown'):result.state==='refused'?'Control refused':'Control outcome unknown; reconcile before submitting a new request';if(result.state==='committed'){selection.value='';confirmed.value=false}}
 catch{status.value='Control outcome unknown; reconcile before submitting a new request'}finally{busy.value=false}
}
</script>
<template>
 <section class="mq-panel" aria-label="Message Queue operations">
  <header><h1>Message Queue</h1><p>Transport custody, independent delivery and recovery.</p></header>
  <nav aria-label="Message Queue sections" class="mq-actions">
   <button v-for="k in kinds" :key="k.id" type="button" :aria-pressed="kind===k.id" :disabled="busy" @click="choose(k.id)">{{ k.label }}</button>
  </nav>
  <div class="mq-actions"><button type="button" :disabled="busy" @click="load()">Refresh</button><button v-if="next" type="button" :disabled="busy" @click="load(next)">Next page</button></div>
  <button v-if="kind==='subscriptions'&&props.control" type="button" :disabled="busy" @click="editSubscription()">Register subscription</button>
  <p role="status" aria-live="polite">{{ status }}</p><p v-if="observed">Qualified observation: <time :datetime="observed">{{ observed }}</time></p>
  <div v-if="rows.length" class="mq-scroll" tabindex="0" role="region" aria-label="Transport records">
   <table><caption>{{ kinds.find(k=>k.id===kind)?.label }} — authorised scope</caption><thead><tr><th v-for="key in keys" :key="key" scope="col">{{ key }}</th><th v-if="(kind==='deliveries'&&props.replay)||((kind==='subscriptions'||kind==='administration')&&props.control)" scope="col">Action</th></tr></thead>
   <tbody><tr v-for="(item,i) in rows" :key="i"><td v-for="key in keys" :key="key">{{ field(item[key]) }}</td><td v-if="kind==='deliveries'&&props.replay"><button v-if="item.state==='quarantined'" type="button" :disabled="busy" @click="prepare(field(item.deliveryId))">Review replay</button></td><td v-if="(kind==='subscriptions'||kind==='administration')&&props.control"><button v-if="kind==='administration'||item.active" type="button" :disabled="busy" @click="prepareControl(item)">{{ kind==='administration'?(item.paused?'Review resume':'Review pause'):'Review revocation' }}</button><button v-if="kind==='subscriptions'" type="button" :disabled="busy" @click="editSubscription(item)">Review change</button></td></tr></tbody></table>
  </div>
  <form v-if="subscriptionEditor" class="mq-recovery" @submit.prevent="reviewSubscription">
   <h2>Subscription registration or change</h2>
   <label>Subscription ID <input v-model="draft.subscriptionId" required maxlength="512" :readonly="draft.expectedRevision>0"></label>
   <label>Consumer ID <input v-model="draft.consumerId" required maxlength="512"></label>
   <label>Producer ID <input v-model="draft.producerId" required maxlength="512"></label>
   <label>Event type <input v-model="draft.eventType" required maxlength="512"></label>
   <label>Schema version <input v-model.number="draft.schemaVersion" type="number" required min="1" step="1"></label>
   <label>Classification <input v-model="draft.classification" required maxlength="512"></label>
   <div class="mq-actions"><button type="submit">Review subscription</button><button type="button" @click="subscriptionEditor=false">Cancel</button></div>
  </form>
  <form v-if="selection" class="mq-recovery" @submit.prevent="replay">
   <h2>Confirm {{ controlRequest ? controlLabel : 'single-delivery replay' }}</h2><p>Target: {{ selection }}</p><p v-if="!controlRequest">Replay may duplicate consumer intake. The source event identity is retained.</p><p v-else>The action is scoped and requires server-side authorisation.</p>
   <label for="mq-reason">Reason</label><textarea id="mq-reason" v-model="reason" maxlength="2048" required :disabled="busy"/>
   <label><input v-model="confirmed" type="checkbox" :disabled="busy"> I confirm this scoped control</label>
   <div class="mq-actions"><button type="submit" :disabled="busy||!confirmed||!reason.trim()">Request control</button><button type="button" :disabled="busy" @click="selection=''">Cancel</button></div>
  </form>
 </section>
</template>
<style scoped>
.mq-panel{display:grid;gap:1rem;padding:1rem;color:inherit;background:transparent;max-width:100%;min-width:0}
.mq-panel h1{font-size:1.5rem;font-weight:600}.mq-panel h2{font-size:1.2rem;font-weight:600}
.mq-actions{display:flex;flex-wrap:wrap;gap:.5rem}.mq-panel button{border:1px solid currentColor;border-radius:.375rem;padding:.5rem .75rem;background:transparent;color:inherit;min-height:44px}.mq-panel button[aria-pressed=true]{font-weight:700;border-width:2px}.mq-panel button:disabled{opacity:.65}.mq-panel :focus-visible{outline:2px solid currentColor;outline-offset:3px}.mq-scroll{overflow:auto;max-width:100%}.mq-panel table{border-collapse:collapse;width:100%;text-align:left}.mq-panel th,.mq-panel td{border-bottom:1px solid currentColor;padding:.6rem;overflow-wrap:anywhere}.mq-recovery{display:grid;gap:.75rem;border:1px solid currentColor;padding:1rem}.mq-recovery textarea{border:1px solid currentColor;background:transparent;color:inherit;min-height:5rem}
</style>
