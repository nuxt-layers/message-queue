<script setup lang="ts">
import { computed, ref, onMounted, nextTick, useId, watch } from 'vue'
import { UiButton, UiBadge, UiSurface, UiWorkspace, UiInput, UiSelectMenu, UiAlert, UiEmptyState } from '#components'
import RecordDetails from './RecordDetails.vue'
import type {QueryFilter,NativeExportRequest,ExportResult} from '../../../src/interrogation.ts'
type Kind = 'overview' | 'subscriptions' | 'deliveries' | 'attempts' | 'custody' | 'controls' | 'administration'
type Item = Record<string, unknown>
type PageResult={state:string;items?:readonly Item[];observedAt?:{instant:string;evidenceId?:string};nextCursor?:string|null}
const props = defineProps<{
 load: (kind: Kind, cursor: string | null) => Promise<PageResult>
 query?: (kind:Kind,cursor:string|null,filter:QueryFilter)=>Promise<PageResult>
 exportData?: (request:NativeExportRequest)=>Promise<ExportResult>
 replay?: (deliveryId:string, reason:string, requestId:string) => Promise<{state:string; auditState?:string}>
 control?: (request:Record<string,unknown>) => Promise<{state:string; auditState?:string}>
 locale?: string
 timeZone?: string
 formatInstant?: (instant:string)=>string
}>()
const kind = ref<Kind>('overview')
const rows = ref<readonly Item[]>([])
const next = ref<string|null>(null)
const observed = ref('')
const evidence = ref('')
const available = ref(false)
const expanded = ref<string|null>(null)
const inspectionId = useId()
const recordKeys:Partial<Record<Kind,string>>={subscriptions:'subscriptionId',deliveries:'deliveryId',attempts:'attemptId',custody:'transportId',controls:'controlId'}
const recordKey=(item:Item)=>String(item[recordKeys[kind.value]??'']??'')
const detailId=(item:Item)=>inspectionId+'-record-'+encodeURIComponent(recordKey(item))
function toggleRecord(item:Item){
 const id=recordKey(item)
 // Inspection remains available even during a submitted or uncertain command.
 // A different focus discards only an unsubmitted review, never an in-flight request.
 if(!busy.value&&!uncertain.value&&(selection.value||subscriptionEditor.value))clearReview()
 expanded.value=expanded.value===id?null:id
}
function rowActionDisabled(item:Item){return busy.value||uncertain.value||(expanded.value!==null&&expanded.value!==recordKey(item))}
const search = ref('')
const stateFilter = ref('')
const appliedFilter = ref<QueryFilter>({search:'',state:''})
const filterDirty = computed(()=>!!props.query&&(search.value.trim()!==appliedFilter.value.search||stateFilter.value!==appliedFilter.value.state))
const exportOpen = ref(false)
const exportFormat = ref<'csv'|'json'>('csv')
const exportScope = ref<'page'|'matching'|'all'>('matching')
const exportNotice = ref('')
const exportTrigger = ref<InstanceType<typeof UiButton>|null>(null)
const exportPanel = ref<HTMLElement|null>(null)
const aggregateView = computed(()=>kind.value==='overview'||kind.value==='administration')
function openExport(){exportScope.value=aggregateView.value||!props.query?'all':'matching';exportNotice.value='';exportOpen.value=!exportOpen.value;if(exportOpen.value)void nextTick(()=>exportPanel.value?.focus())}
function closeExport(){exportOpen.value=false;void nextTick(()=>{const button=exportTrigger.value?.$el;if(button instanceof HTMLButtonElement)button.focus()})}
async function requestExport(){
 if(!props.exportData||busy.value||uncertain.value||!available.value||filterDirty.value)return
 const scope=aggregateView.value?'all':exportScope.value
 if(!props.query&&scope!=='all')return
 const request:NativeExportRequest={kind:kind.value,format:exportFormat.value,scope,filter:scope==='all'?{}:appliedFilter.value,...(scope==='page'?{cursor:pageCursor.value}:{})}
 busy.value=true;exportNotice.value='Preparing authorised export…'
 try{
  const result=await props.exportData(request)
  if(result.state!=='available'){exportNotice.value=result.state==='too-large'?'Export exceeds the 1,000-record or 2 MiB limit. Narrow the filters and try again.':result.state==='refused'?'Export not authorised.':'Export unavailable; no file released.';return}
  const url=URL.createObjectURL(new Blob([result.content],{type:result.mediaType}))
  const link=document.createElement('a');link.href=url;link.download=result.filename;document.body.append(link);link.click();link.remove();setTimeout(()=>URL.revokeObjectURL(url),1000)
  exportNotice.value='Export prepared: '+result.rowCount+' records. Release evidence '+result.controlId+'; Audit pending.'
  closeExport()
 }catch{exportNotice.value='Export unavailable; no confirmed file release.'}finally{busy.value=false}
}
function applyFilters(){if(busy.value||uncertain.value||!props.query)return;appliedFilter.value={search:search.value.trim(),state:stateFilter.value};previous.value=[];void load()}
watch([search,stateFilter],()=>{expanded.value=null;if(!busy.value&&!uncertain.value)clearReview()})
const commandNotice = ref('')
const uncertain = ref(false)
const pageCursor = ref<string|null>(null)
const previous = ref<(string|null)[]>([])
const confirmationPanel = ref<HTMLElement|null>(null)
const editorPanel = ref<HTMLElement|null>(null)
const returnFocus = ref<HTMLElement|null>(null)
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
const kinds: {id:Kind;label:string}[] = [{id:'overview',label:'Dashboard'},{id:'subscriptions',label:'Subscriptions'},{id:'deliveries',label:'Deliveries and recovery'},{id:'attempts',label:'Attempt history'},{id:'custody',label:'Custody history'},{id:'controls',label:'Control evidence'},{id:'administration',label:'Administration'}]
const columns: Record<Kind,string[]> = {overview:[],subscriptions:['subscriptionId','consumerId','producerId','eventType','schemaVersion','classification','revision','active'],deliveries:['deliveryId','eventId','consumerId','state','attempts','replayCount','acceptedAt'],attempts:['attemptId','deliveryId','ordinal','outcome','startedAt','finishedAt'],custody:['transportId','eventId','producerId','eventType','correlationId','acceptedAt'],controls:['controlId','action','targetId','occurredAt','auditState'],administration:['targetId','paused','revision','providerEvidence']}
const keys = computed(()=>columns[kind.value])
const field = (v:unknown) => v===null||v===undefined?'—':typeof v==='string'||typeof v==='number'||typeof v==='boolean'?String(v):'—'
async function load(cursor:string|null=null) {
 if(busy.value)return
 expanded.value=null;if(!uncertain.value)clearReview();busy.value=true;status.value='Loading';rows.value=[];next.value=null;observed.value='';evidence.value='';available.value=false
 try {
  const r=props.query?await props.query(kind.value,cursor,appliedFilter.value):await props.load(kind.value,cursor)
  if(r.state!=='available'){status.value=r.state==='refused'?'Access denied':'Transport information unavailable';return}
  rows.value=r.items??[];next.value=r.nextCursor??null;observed.value=r.observedAt?.instant??'';evidence.value=r.observedAt?.evidenceId??'';available.value=true;pageCursor.value=cursor
  status.value=rows.value.length?'Page loaded':'No records in this scope'
 }catch{status.value='Transport information unavailable'}finally{busy.value=false}
}
function choose(k:Kind){if(busy.value||uncertain.value)return;kind.value=k;selection.value='';controlRequest.value=null;subscriptionEditor.value=false;reason.value='';confirmed.value=false;search.value='';stateFilter.value='';appliedFilter.value={search:'',state:''};exportOpen.value=false;exportNotice.value='';commandNotice.value='';previous.value=[];void load()}
function refresh(){if(filterDirty.value){applyFilters();return}previous.value=[];void load()}
function nextPage(){if(!next.value)return;previous.value.push(pageCursor.value);void load(next.value)}
function previousPage(){if(!previous.value.length)return;void load(previous.value.pop()??null)}
onMounted(()=>{void load()})
function rememberFocus(){if(document.activeElement instanceof HTMLElement)returnFocus.value=document.activeElement}
function prepare(id:string){rememberFocus();subscriptionEditor.value=false;controlRequest.value=null;selection.value=id;reason.value='';confirmed.value=false;uncertain.value=false;requestId.value=globalThis.crypto.randomUUID();void nextTick(()=>confirmationPanel.value?.focus())}
function clearReview(){selection.value='';subscriptionEditor.value=false;controlRequest.value=null;reason.value='';confirmed.value=false;requestId.value=''}
function cancel(){clearReview();void nextTick(()=>returnFocus.value?.focus())}
function editSubscription(item?:Item){
 if(item?rowActionDisabled(item):busy.value||uncertain.value)return
 expanded.value=item?recordKey(item):null
 rememberFocus();selection.value='';subscriptionEditor.value=true;void nextTick(()=>editorPanel.value?.focus())
 draft.value=item?{subscriptionId:field(item.subscriptionId),consumerId:field(item.consumerId),producerId:field(item.producerId),eventType:field(item.eventType),schemaVersion:Number(item.schemaVersion),classification:field(item.classification),expectedRevision:Number(item.revision)}:{subscriptionId:'',consumerId:'',producerId:'',eventType:'',schemaVersion:1,classification:'',expectedRevision:0}
}
function reviewSubscription(){
 const {subscriptionId,...details}=draft.value
 if(!subscriptionId.trim()||!details.consumerId.trim()||!details.producerId.trim()||!details.eventType.trim()||!details.classification.trim()||!Number.isInteger(details.schemaVersion)||details.schemaVersion<1)return
 prepare(subscriptionId);controlLabel.value='subscription registration or change';controlRequest.value={action:'subscription-put',targetId:subscriptionId,...details};subscriptionEditor.value=false
}
function prepareControl(item:Item){
 if(rowActionDisabled(item))return
 if(kind.value!=='administration')expanded.value=recordKey(item)
 const action=kind.value==='administration'?(item.paused?'dispatch-resume':'dispatch-pause'):'subscription-revoke'
 const targetId=kind.value==='administration'?'dispatch':field(item.subscriptionId)
 prepare(targetId);controlLabel.value=action;controlRequest.value={action,targetId,expectedRevision:item.revision}
}
function prepareReplay(item:Item){if(rowActionDisabled(item))return;expanded.value=recordKey(item);prepare(field(item.deliveryId))}
async function replay(){
 if(!available.value||(controlRequest.value?!props.control:!props.replay)||!confirmed.value||!selection.value||!reason.value.trim()||busy.value)return
 busy.value=true
 let committed=false
 try{const result=controlRequest.value?await props.control!({...controlRequest.value,reason:reason.value,requestId:requestId.value}):await props.replay!(selection.value,reason.value,requestId.value);commandNotice.value=result.state==='committed'?'Control committed; Audit: '+(result.auditState??'unknown'):result.state==='refused'?'Control refused':'Control outcome unknown; reconcile before submitting a new request';uncertain.value=result.state!=='committed'&&result.state!=='refused';if(result.state==='committed'){committed=true;cancel();confirmed.value=false}}
 catch{uncertain.value=true;commandNotice.value='Control outcome unknown; retry the same request to reconcile.'}finally{busy.value=false}
 if(committed)refresh()
}

const labels:Record<string,string>={subscriptionId:'Subscription',consumerId:'Consumer',producerId:'Producer',eventType:'Event type',schemaVersion:'Schema version',classification:'Classification',revision:'Revision',active:'Status',deliveryId:'Delivery ID',eventId:'Event ID',state:'Delivery state',attempts:'Attempts',replayCount:'Replays',acceptedAt:'Accepted',attemptId:'Attempt ID',ordinal:'Attempt no.',outcome:'Outcome',startedAt:'Started',finishedAt:'Finished',transportId:'Transport ID',correlationId:'Correlation ID',controlId:'Control ID',action:'Action',targetId:'Target',occurredAt:'Occurred',auditState:'Audit custody',paused:'Dispatch policy',providerEvidence:'Provider evidence',clockEvidence:'Clock evidence',finishEvidence:'Finish evidence',policyRevision:'Policy revision',configurationRevision:'Applied configuration revision',configurationSourceRevision:'Configuration source revision',lifecycleRevision:'Lifecycle revision',preserved:'Preservation hold',payloadRetiredAt:'Payload retired at',retirementClockEvidence:'Retirement Clock evidence'}
const descriptions:Record<Kind,string>={overview:'Current scoped transport counts and assurance.',subscriptions:'Producer-to-consumer routing and subscription revisions.',deliveries:'Independent consumer delivery dispositions and bounded recovery.',attempts:'Recorded delivery attempts; newest first within this page.',custody:'Accepted source events, correlation and provenance.',controls:'Committed administrative evidence and independent Audit custody.',administration:'Dispatch policy and observed provider evidence.'}
const icons:Record<Kind,string>={overview:'M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z',subscriptions:'M12 3v5 M5 16v-4h14v4 M12 8v4 M3 16h4v5H3z M17 16h4v5h-4z M10 3h4v5h-4z',deliveries:'M3 7l9-4 9 4-9 4z M3 7v10l9 4 9-4V7 M12 11v10',attempts:'M3 12a9 9 0 1 0 3-7 M3 4v8h8 M12 7v5l3 2',custody:'M3 4h18v5H3z M5 9v11h14V9 M10 13h4',controls:'M6 4h12v17H6z M9 4V2h6v2 M9 10h6 M9 14h6 M9 18h4',administration:'M4 7h16 M4 17h16 M8 4v6 M16 14v6'}
const stateNames:Record<string,string>={'retry-wait':'Retry waiting','not-observed':'Not observed','pointer-check-passed':'Scoped pointer check passed','degraded':'Pointer inconsistency','unavailable':'Provider observation unavailable','configuration-apply':'Configuration applied','preservation-hold':'Preservation hold','preservation-release':'Preservation released','payload-retire':'Payload retired','subscription-put':'Subscription registered / changed','subscription-revoke':'Subscription revoked','dispatch-pause':'Dispatch paused','dispatch-resume':'Dispatch resumed','acknowledged':'Acknowledged','unknown':'Unknown','pending':'Pending','leased':'Leased','quarantined':'Quarantined','revoked':'Revoked','accepted':'Accepted','refused':'Refused','retry':'Retry'}
const statuses=['pending','leased','acknowledged','retry-wait','quarantined','unknown','revoked']
const summary=computed(()=>kind.value==='overview'&&available.value?rows.value[0]:undefined)
const distribution=computed(()=>{const raw=summary.value?.deliveryCounts;return raw&&typeof raw==='object'&&!Array.isArray(raw)?raw as Record<string,unknown>:null})
const count=(v:unknown)=>typeof v==='string'&&/^\d+$/.test(v)?Number(v):typeof v==='number'&&Number.isSafeInteger(v)&&v>=0?v:null
const stateCount=(state:string)=>distribution.value?count(distribution.value[state]??'0'):null
const total=computed(()=>distribution.value?statuses.reduce((sum,state)=>sum+(stateCount(state)??0),0):null)
const metric=(v:unknown)=>count(v)?.toLocaleString(props.locale??'en-GB')??'—'
const metrics=computed(()=>[{label:'Events in custody',value:metric(summary.value?.custodyCount),icon:icons.custody},{label:'Active subscriptions',value:metric(summary.value?.activeSubscriptions),icon:icons.subscriptions},{label:'Acknowledged deliveries',value:metric(stateCount('acknowledged')),icon:'M4 12l5 5L20 6'},{label:'Awaiting Audit acceptance',value:metric(summary.value?.pendingAudit),icon:icons.controls}])
const displayState=(v:unknown)=>stateNames[field(v)]??field(v)
const tone=(v:unknown):'success'|'error'|'warning'|'notification'|'info'|'neutral'=>['acknowledged','accepted','active','enabled','pointer-check-passed'].includes(field(v))?'success':['quarantined','refused','degraded','unavailable'].includes(field(v))?'error':['retry-wait','unknown','paused','not-observed'].includes(field(v))?'warning':field(v)==='pending'?'notification':field(v)==='leased'?'info':'neutral'
const timestamp=(v:unknown)=>{if(typeof v!=='string'||!Number.isFinite(Date.parse(v)))return '—';try{return props.formatInstant?props.formatInstant(v):new Intl.DateTimeFormat(props.locale??'en-GB',{dateStyle:'medium',timeStyle:'medium',timeZone:props.timeZone??'UTC'}).format(new Date(v))+' '+(props.timeZone??'UTC')}catch{return v}}
const identifier=(key:string,v:unknown)=>['deliveryId','eventId','transportId','attemptId','controlId','correlationId'].includes(key)&&typeof v==='string'&&v.length>20
const brief=(v:unknown)=>{const value=field(v);return value.length>20?value.slice(0,8)+'…'+value.slice(-6):value}
const visibleRows=computed(()=>{const term=search.value.trim().toLocaleLowerCase();let list=props.query?rows.value:rows.value.filter(item=>(!term||Object.values(item).some(v=>field(v).toLocaleLowerCase().includes(term)))&&(!stateFilter.value||item.state===stateFilter.value));if(kind.value==='attempts')list=[...list].sort((a,b)=>Date.parse(field(b.startedAt))-Date.parse(field(a.startedAt)));return list})
const selectedLabel=computed(()=>kinds.find(k=>k.id===kind.value)?.label??'')
const actionColumn=computed(()=>available.value&&((kind.value==='deliveries'&&!!props.replay)||(kind.value==='subscriptions'&&!!props.control)))
const percent=(state:string)=>total.value?Math.round((stateCount(state)??0)/total.value*100):0
const dispatchLabel=(v:unknown)=>v===true?'Paused':v===false?'Enabled':'Unknown'
const dispatchTone=(v:unknown)=>v===false?'success':'warning'
const commandTone=computed(()=>uncertain.value?'warning':commandNotice.value==='Control refused'?'error':'success')
const exportTone=computed(()=>exportNotice.value.startsWith('Export prepared:')?'success':exportNotice.value.startsWith('Preparing')?'info':'warning')
const nativeFieldClass='min-h-[44px] w-full min-w-0 rounded-control border border-edge-input-default bg-fill-input-default px-step-sm py-step-xs text-body text-pen-input-default focus-visible:outline-focus focus-visible:outline-offset-focus focus-visible:outline-edge-input-focus disabled:border-edge-input-disabled disabled:bg-fill-input-disabled disabled:text-pen-input-disabled'
function clearFilters(){if(busy.value||uncertain.value)return;search.value='';stateFilter.value='';if(props.query)applyFilters()}
</script>
<template>
 <UiSurface as="section" :bordered="false" class="mq-panel gap-step-md" aria-label="Message Queue operations">
  <header class="mq-header">
   <h1 class="text-title font-bold wrap-anywhere">Message Queue</h1>
   <UiButton touch-target variant="secondary" type="button" :disabled="busy||uncertain" @click="refresh"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M20 7v5h-5 M4 17v-5h5 M5 7a8 8 0 0 1 13-2l2 7 M19 17a8 8 0 0 1-13 2l-2-7"/></svg> Refresh</UiButton>
  </header>
  <nav aria-label="Message Queue sections" class="min-w-0">
   <ul class="flex min-w-0 flex-wrap items-stretch gap-step-xs border-b border-edge-base-default pb-step-xs">
    <li v-for="k in kinds" :key="k.id" class="min-w-0 max-w-full">
     <button type="button" :aria-pressed="kind===k.id" :disabled="busy||uncertain" @click="choose(k.id)"
       class="flex min-h-[44px] min-w-[44px] max-w-full items-center justify-center gap-step-xs rounded-control px-step-sm py-step-xs text-body font-medium no-underline focus-visible:outline-focus focus-visible:outline-offset-focus focus-visible:outline-edge-base-focus disabled:opacity-50 disabled:cursor-not-allowed"
       :class="kind===k.id ? 'border-b-2 border-edge-base-selected bg-fill-base-selected text-pen-base-selected' : 'border-0 bg-fill-base-default text-pen-base-default hover:bg-fill-base-hover hover:text-pen-base-hover active:bg-fill-base-pressed active:text-pen-base-pressed'">
      <svg class="size-5 shrink-0" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path :d="icons[k.id]"/></svg><span class="min-w-0 wrap-anywhere">{{ k.label }}</span>
     </button>
    </li>
   </ul>
  </nav>
  <UiWorkspace>
   <div class="mq-content gap-step-md">
  <p class="text-body text-pen-muted-default wrap-anywhere">Transport custody, routing and delivery assurance</p>
  <slot name="scope" />
  <div class="mq-toolbar">
   <div><h2 class="text-heading font-bold wrap-anywhere">{{ selectedLabel }}</h2><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">{{ descriptions[kind] }}</p></div>
   <div class="mq-actions">
    <UiButton touch-target variant="secondary" v-if="available&&props.exportData" ref="exportTrigger" type="button" :aria-expanded="exportOpen" :aria-controls="inspectionId+'-export'" :disabled="busy||uncertain||filterDirty" @click="openExport"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3v12 M7 10l5 5 5-5 M4 16v5h16v-5"/></svg> Export <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg></UiButton>
    <UiButton touch-target variant="primary" v-if="available&&kind==='subscriptions'&&props.control" type="button" :disabled="busy||uncertain" @click="editSubscription()">Register subscription</UiButton>
   </div>
  </div>
  <form v-show="exportOpen" :id="inspectionId+'-export'" ref="exportPanel" tabindex="-1" class="mq-surface mq-section rounded-panel border border-edge-base-default bg-fill-base-default text-pen-base-default p-step-md mq-export" aria-label="Native data export" @submit.prevent="requestExport">
   <div><h3 class="text-heading font-semibold wrap-anywhere">Export authorised data</h3><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">A fresh, payload-free query. Up to 1,000 records and 2 MiB; release intent is recorded before download.</p></div>
   <div class="mq-export-fields">
    <label>Export format<select v-model="exportFormat" :disabled="busy" :class="nativeFieldClass"><option value="csv">CSV — spreadsheet</option><option value="json">JSON — structured data</option></select></label>
    <label v-if="!aggregateView">Export scope<select v-model="exportScope" :disabled="busy" :class="nativeFieldClass"><option v-if="props.query" value="page">Current page (fresh query)</option><option v-if="props.query" value="matching">All matching records</option><option value="all">All authorised records (ignore filters)</option></select></label>
   </div>
   <p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">Export reflects its own observation time, not a frozen copy of this screen. CSV includes a metadata row and formula-injection protection.</p>
   <div class="mq-actions"><UiButton touch-target variant="primary" type="submit" :disabled="busy||uncertain||filterDirty">Download export</UiButton><UiButton touch-target variant="secondary" type="button" :disabled="busy" @click="closeExport">Cancel export</UiButton></div>
  </form>
  <UiAlert v-if="exportNotice" :tone="exportTone" class="wrap-anywhere">{{ exportNotice }}</UiAlert>
  <div class="mq-observation"><p role="status" aria-live="polite">{{ status }}</p><p v-if="observed" class="mq-muted text-caption text-pen-muted-default wrap-anywhere">Qualified observation: <time :datetime="observed" :title="evidence">{{ timestamp(observed) }}</time></p></div>
  <UiAlert v-if="commandNotice" :tone="commandTone" class="wrap-anywhere">{{ commandNotice }}</UiAlert>
  <slot v-if="kind==='administration'" name="administration" />
  <div v-if="available&&kind==='overview'&&summary" class="mq-overview">
   <div class="mq-metrics gap-step-md">
    <UiSurface as="article" v-for="m in metrics" :key="m.label" class="mq-metric gap-step-sm"><div><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">{{ m.label }}</p><strong class="text-title font-semibold tabular-nums wrap-anywhere">{{ m.value }}</strong></div><svg viewBox="0 0 24 24" aria-hidden="true"><path :d="m.icon"/></svg></UiSurface>
   </div>
   <div class="mq-split gap-step-md">
    <UiSurface class="mq-section gap-step-md"><h3 class="text-heading font-semibold wrap-anywhere">Delivery distribution</h3><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">{{ metric(total) }} independent deliveries in authorised scope</p>
     <div v-for="state in statuses" :key="state" class="mq-distribution"><span>{{ displayState(state) }}</span><div class="mq-track" aria-hidden="true"><div :class="'mq-bar mq-'+tone(state)" :style="{width:percent(state)+'%'}"/></div><strong>{{ metric(stateCount(state)) }}</strong></div>
    </UiSurface>
    <UiSurface class="mq-section gap-step-md"><h3 class="text-heading font-semibold wrap-anywhere">Operational assurance</h3><dl class="mq-details"><div><dt>Dispatch policy</dt><dd><UiBadge class="mq-tag" :tone="dispatchTone(summary.dispatchPaused)">{{ dispatchLabel(summary.dispatchPaused) }}</UiBadge></dd></div><div><dt>Provider health</dt><dd><UiBadge class="mq-tag" :tone="tone(summary.providerEvidence)">{{ displayState(summary.providerEvidence) }}</UiBadge></dd></div><div><dt>Clock evidence</dt><dd>{{ evidence||'Unavailable' }}</dd></div></dl><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">The scoped provider check verifies queue readability and transport pointers only. Worker liveness, recovery coverage and provider availability under load are not established. Audit custody is independent of delivery acknowledgement.</p></UiSurface>
   </div>
  </div>
  <section v-else-if="available&&kind==='administration'&&rows[0]" class="mq-split gap-step-md">
   <UiSurface as="article" class="mq-section gap-step-md"><h3 class="text-heading font-semibold wrap-anywhere">Dispatch policy</h3><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">Pause stops new disclosure; existing custody is retained.</p><dl class="mq-details"><div><dt>Status</dt><dd><UiBadge class="mq-tag" :tone="dispatchTone(rows[0].paused)">{{ dispatchLabel(rows[0].paused) }}</UiBadge></dd></div><div><dt>Revision</dt><dd>{{ field(rows[0].revision) }}</dd></div></dl><UiButton touch-target variant="secondary" v-if="props.control" type="button" :disabled="busy||uncertain" @click="prepareControl(rows[0])">{{ rows[0].paused?'Review resume':'Review pause' }}</UiButton></UiSurface>
   <UiSurface as="article" class="mq-section gap-step-md"><h3 class="text-heading font-semibold wrap-anywhere">Provider assurance</h3><UiBadge class="mq-tag" :tone="tone(rows[0].providerEvidence)">{{ displayState(rows[0].providerEvidence) }}</UiBadge><p>Applied configuration: {{ rows[0].configurationRevision ?? "Unknown" }} · {{ rows[0].configurationSourceRevision ?? "Unknown" }}</p><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">Scope-limited queue readability and pointer evidence only; worker liveness and backup/recovery are not observed. Do not infer availability from the dispatch policy.</p></UiSurface>
  </section>
  <UiSurface v-else-if="available&&kind!=='overview'&&kind!=='administration'" as="section" class="mq-records gap-step-md">
   <form class="mq-filters" @submit.prevent="applyFilters"><label>{{ props.query?'Search authorised records':'Search this page' }}<UiInput v-model="search" type="search" maxlength="256" :disabled="busy||uncertain" placeholder="Identifier, consumer, event…" class="mt-0! min-h-[44px]!" /></label><label v-if="kind==='deliveries'">Delivery state<UiSelectMenu v-model="stateFilter" :items="statuses" :item-labels="stateNames" placeholder="All states" :disabled="busy||uncertain" class="min-h-[44px] w-full"/></label><div class="mq-actions"><UiButton touch-target variant="primary" v-if="props.query" type="submit" :disabled="busy||uncertain||!filterDirty">Apply filters</UiButton><UiButton touch-target variant="quiet" v-if="search||stateFilter||appliedFilter.search||appliedFilter.state" type="button" :disabled="busy||uncertain" @click="clearFilters">Clear filters</UiButton></div></form>
   <p class="mq-muted text-caption text-pen-muted-default wrap-anywhere" role="status">{{ props.query?visibleRows.length.toLocaleString(props.locale??'en-GB')+' records on this page':visibleRows.length.toLocaleString(props.locale??'en-GB')+' of '+rows.length.toLocaleString(props.locale??'en-GB')+' records on this page' }}<span v-if="filterDirty"> · unapplied filters</span></p>
   <div v-if="visibleRows.length" class="mq-scroll" tabindex="0" role="region" aria-label="Transport records">
    <table><caption>{{ selectedLabel }} — authorised scope</caption><thead><tr><th scope="col" class="mq-expand-cell"><span class="mq-sr-only">Details</span></th><th v-for="key in keys" :key="key" scope="col">{{ labels[key]??key }}</th><th v-if="actionColumn" scope="col">Actions</th></tr></thead>
    <tbody><template v-for="item in visibleRows" :key="recordKey(item)">
     <tr :class="{'mq-expanded':expanded===recordKey(item)}"><td class="mq-expand-cell"><UiButton touch-target variant="secondary" type="button" class="mq-disclosure" :aria-expanded="expanded===recordKey(item)" :aria-controls="detailId(item)" :aria-label="'Inspect '+recordKey(item)" :title="expanded===recordKey(item)?'Collapse details':'Expand details'" @click="toggleRecord(item)"><svg viewBox="0 0 24 24" aria-hidden="true"><path :d="expanded===recordKey(item)?'M6 9l6 6 6-6':'M9 6l6 6-6 6'"/></svg></UiButton></td><td v-for="key in keys" :key="key">
     <UiBadge v-if="key==='active'" class="mq-tag" :tone="item[key]?'success':'neutral'">{{ item[key]?'Active':'Inactive' }}</UiBadge>
     <UiBadge v-else-if="['state','outcome','auditState'].includes(key)" class="mq-tag" :tone="tone(item[key])">{{ displayState(item[key]) }}</UiBadge>
     <time v-else-if="['acceptedAt','startedAt','finishedAt','occurredAt'].includes(key)" :datetime="typeof item[key]==='string'?item[key]:undefined" :title="field(item[key])">{{ timestamp(item[key]) }}</time>
     <span v-else-if="identifier(key,item[key])" class="mq-id" :title="field(item[key])">{{ brief(item[key]) }}</span>
     <span v-else-if="key==='action'">{{ displayState(item[key]) }}</span>
     <span v-else>{{ field(item[key]) }}</span>
    </td><td v-if="actionColumn"><div class="mq-actions"><UiButton touch-target variant="secondary" v-if="kind==='deliveries'&&item.state==='quarantined'" type="button" :disabled="rowActionDisabled(item)" @click="prepareReplay(item)">Review replay</UiButton><template v-if="kind==='subscriptions'"><UiButton touch-target variant="secondary" type="button" :disabled="rowActionDisabled(item)" @click="editSubscription(item)">Review change</UiButton><UiButton touch-target variant="secondary" v-if="item.active" type="button" :disabled="rowActionDisabled(item)" @click="prepareControl(item)">Review revocation</UiButton></template></div></td>
    </tr><tr v-show="expanded===recordKey(item)" :id="detailId(item)" class="mq-detail-row"><td :colspan="keys.length+1+(actionColumn?1:0)"><div v-if="expanded===recordKey(item)" class="mq-detail-content"><RecordDetails :kind="kind" :item="item" :labels="labels"/></div></td></tr>
    </template></tbody></table>
   </div>
   <UiEmptyState v-else :title="rows.length||appliedFilter.search||appliedFilter.state?'No matching records.':'No records in this scope.'"><template #icon><svg viewBox="0 0 24 24" class="mq-empty-icon" aria-hidden="true"><path :d="icons[kind]"/></svg></template></UiEmptyState>
   <footer class="mq-pagination"><UiButton touch-target variant="secondary" type="button" :disabled="busy||uncertain||filterDirty||!previous.length" @click="previousPage">Previous page</UiButton><UiButton touch-target variant="secondary" type="button" :disabled="busy||uncertain||filterDirty||!next" @click="nextPage">Next page</UiButton><span class="mq-muted text-caption text-pen-muted-default wrap-anywhere">Page {{ previous.length+1 }} · {{ props.query?'filters apply across authorised history':'filters apply to this page only' }}</span></footer>
  </UiSurface>
  <UiEmptyState v-else-if="available" title="No records in this scope." />
  <UiAlert v-else-if="!available&&!busy" :tone="status==='Access denied'?'error':'warning'">No verified operational information is available. Refresh to try again.</UiAlert>
  <form v-if="subscriptionEditor&&available&&props.control" ref="editorPanel" tabindex="-1" class="mq-surface mq-section rounded-panel border border-edge-base-default bg-fill-base-default text-pen-base-default p-step-md" @submit.prevent="reviewSubscription">
   <h3 class="text-heading font-semibold wrap-anywhere">Subscription registration or change</h3><p class="mq-muted text-caption text-pen-muted-default wrap-anywhere">Specify the producer, consumer and exact event contract. Review before committing.</p>
   <div class="mq-fields">
    <label>Subscription ID<UiInput v-model="draft.subscriptionId" required maxlength="512" :readonly="draft.expectedRevision>0" class="mt-0! min-h-[44px]!"/></label><label>Consumer ID<UiInput v-model="draft.consumerId" required maxlength="512" class="mt-0! min-h-[44px]!"/></label><label>Producer ID<UiInput v-model="draft.producerId" required maxlength="512" class="mt-0! min-h-[44px]!"/></label><label>Event type<UiInput v-model="draft.eventType" required maxlength="512" class="mt-0! min-h-[44px]!"/></label><label>Schema version<input v-model.number="draft.schemaVersion" type="number" required min="1" step="1" :class="nativeFieldClass"></label><label>Classification<UiInput v-model="draft.classification" required maxlength="512" class="mt-0! min-h-[44px]!"/></label>
   </div><div class="mq-actions"><UiButton touch-target variant="primary" type="submit">Review subscription</UiButton><UiButton touch-target variant="secondary" type="button" @click="cancel">Cancel</UiButton></div>
  </form>
  <form v-if="selection&&available" ref="confirmationPanel" tabindex="-1" class="mq-surface mq-section rounded-panel border border-edge-base-default bg-fill-base-default text-pen-base-default p-step-md mq-confirm" @submit.prevent="replay">
   <h3 class="text-heading font-semibold wrap-anywhere">Confirm {{ controlRequest ? controlLabel : 'single-delivery replay' }}</h3><p>Target: <span class="mq-id">{{ selection }}</span></p><p v-if="!controlRequest">Replay may duplicate consumer intake. The source event identity is retained.</p><p v-else>The action is scoped and requires server-side authorisation.</p>
   <dl v-if="controlRequest" class="mq-details"><div v-for="(value,key) in controlRequest" :key="key"><dt>{{ labels[key]??key }}</dt><dd>{{ field(value) }}</dd></div></dl>
   <label>Reason<textarea :class="nativeFieldClass" v-model="reason" maxlength="2048" required :disabled="busy||uncertain"/></label>
   <label class="mq-check"><input v-model="confirmed" type="checkbox" :disabled="busy||uncertain"> I confirm this scoped control</label>
   <UiAlert v-if="uncertain" tone="warning">The outcome is unknown. Reconcile by submitting exactly the same request; its identity and reason are retained.</UiAlert>
   <div class="mq-actions"><UiButton touch-target variant="primary" type="submit" :disabled="busy||!confirmed||!reason.trim()">{{ uncertain?'Reconcile request':'Request control' }}</UiButton><UiButton touch-target variant="secondary" type="button" :disabled="busy||uncertain" @click="cancel">Cancel</UiButton></div>
  </form>
   </div>
  </UiWorkspace>
 </UiSurface>
</template>
<style scoped>
.mq-panel,.mq-content{display:grid;grid-template-columns:minmax(0,1fr);max-width:100%;min-width:0}
.mq-panel > *,.mq-content > *{min-width:0;max-width:100%}
.mq-content,.mq-overview,.mq-section,.mq-records{display:grid;min-width:0}
.mq-content,.mq-overview{gap:1rem}
.mq-header,.mq-toolbar,.mq-observation,.mq-brand,.mq-actions,.mq-pagination{display:flex;flex-wrap:wrap;align-items:center;gap:.75rem;min-width:0}
.mq-header,.mq-toolbar,.mq-observation{justify-content:space-between}
.mq-brand{flex:1;min-width:min(100%,16rem)}.mq-brand>div{min-width:0}
.mq-panel svg{width:1.125rem;height:1.125rem;flex:none;fill:none;stroke:currentColor;stroke-width:1.5;stroke-linecap:round;stroke-linejoin:round}
.mq-panel button{gap:.45rem;overflow-wrap:anywhere}
.mq-panel :focus-visible:not(button){outline:2px solid var(--api-edge-base-focus,currentColor);outline-offset:2px}
.mq-metrics,.mq-split{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,13rem),1fr));gap:1rem}
.mq-split{grid-template-columns:repeat(auto-fit,minmax(min(100%,21rem),1fr));align-items:start}
.mq-section{gap:1rem}.mq-metric{display:flex;justify-content:space-between;align-items:flex-start;min-width:0}
.mq-metric strong{display:block;font-weight:650;font-variant-numeric:tabular-nums;overflow-wrap:anywhere}.mq-metric svg{width:1.4rem;height:1.4rem}
.mq-distribution{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1.4fr) minmax(2.5rem,auto);align-items:center;gap:.5rem;min-width:0}.mq-distribution>span{overflow-wrap:anywhere}.mq-distribution strong{text-align:end;font-variant-numeric:tabular-nums}
.mq-track{height:.45rem;background:var(--api-fill-floor-default,Canvas);border-radius:1rem;overflow:hidden}.mq-bar{height:100%;background:var(--api-pen-muted-default,GrayText);border-radius:1rem}
.mq-bar.mq-success{background:var(--api-pen-success-default,GrayText)}.mq-bar.mq-warning{background:var(--api-pen-warning-default,GrayText)}.mq-bar.mq-error{background:var(--api-pen-error-default,GrayText)}.mq-bar.mq-notification{background:var(--api-pen-notification-default,GrayText)}.mq-bar.mq-info{background:var(--api-pen-info-default,GrayText)}
.mq-details{display:grid;gap:.65rem;min-width:0}.mq-details>div{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:.5rem;padding-bottom:.5rem;border-bottom:1px solid var(--api-edge-base-default,GrayText)}.mq-details dd{overflow-wrap:anywhere;min-width:0;margin:0}.mq-details dt{font-weight:500}
.mq-filters{display:flex;flex-wrap:wrap;align-items:end;gap:1rem;min-width:0}.mq-filters label{flex:1;min-width:min(100%,12rem)}.mq-export{max-width:48rem}
.mq-export-fields,.mq-fields{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,15rem),1fr));gap:1rem}
.mq-panel label:not(.mq-check){display:grid;gap:.35rem;font-weight:500;min-width:0}.mq-panel textarea{min-height:6rem}.mq-check{display:flex;align-items:center;gap:.5rem;min-height:44px}.mq-check input{width:1.15rem;height:1.15rem;flex:none}.mq-confirm{border-inline-start-width:4px;border-inline-start-color:var(--api-edge-warning-default,GrayText)}.mq-confirm .mq-id{overflow-wrap:anywhere}
.mq-scroll{overflow:auto;max-width:100%;min-width:0;padding:3px;container-type:inline-size}.mq-panel table{border-collapse:collapse;width:100%;text-align:start}.mq-panel caption{text-align:start;padding:.75rem 0;font-weight:600}.mq-panel th,.mq-panel td{border-bottom:1px solid var(--api-edge-base-default,GrayText);padding:.7rem .85rem;vertical-align:top}.mq-panel th{white-space:nowrap;font-weight:600;background:var(--api-fill-floor-default,Canvas);color:var(--api-pen-floor-default,CanvasText)}.mq-panel td{min-width:5rem;max-width:22rem;overflow-wrap:anywhere}.mq-panel td:has(.mq-tag),.mq-panel td:has(.mq-id){white-space:nowrap}.mq-panel td:has(time){min-width:11rem}.mq-id{font-family:ui-monospace,monospace;font-size:.875em}.mq-pagination{justify-content:flex-start}.mq-panel svg.mq-empty-icon{width:2rem;height:2rem}
@container workspace (max-width: 34rem){.mq-toolbar,.mq-observation{align-items:flex-start;flex-direction:column}.mq-filters label{flex-basis:100%}.mq-distribution{grid-template-columns:minmax(0,1fr) minmax(0,.8fr) auto}}
.mq-sr-only{position:absolute;width:1px;height:1px;padding:0;margin:-1px;overflow:hidden;clip:rect(0,0,0,0);white-space:nowrap;border:0}
.mq-panel th.mq-expand-cell,.mq-panel td.mq-expand-cell{width:3.5rem;min-width:3.5rem;max-width:3.5rem;padding:.25rem .4rem;vertical-align:middle}.mq-panel button.mq-disclosure{width:44px;height:44px;padding:.25rem}.mq-panel button.mq-disclosure[aria-expanded=true]{background:var(--api-fill-base-selected,Canvas);color:var(--api-pen-base-selected,CanvasText);border-color:var(--api-edge-base-selected,GrayText)}
.mq-panel tbody tr:not(.mq-detail-row):not(.mq-expanded):hover>td{background:var(--api-fill-base-hover,Canvas);color:var(--api-pen-base-hover,CanvasText)}
.mq-panel tr.mq-expanded>td,.mq-panel tr.mq-detail-row>td{background:var(--api-fill-primary-default,Canvas);color:var(--api-pen-primary-default,CanvasText)}
.mq-panel tr.mq-expanded>td:first-child,.mq-panel tr.mq-detail-row>td{box-shadow:inset 3px 0 0 var(--api-edge-primary-selected,Highlight)}
.mq-panel tr.mq-expanded>td{border-bottom-color:var(--api-edge-primary-default,GrayText)}.mq-panel tr.mq-detail-row>td{padding:.75rem 1rem;max-width:none;white-space:normal}.mq-detail-content{max-width:calc(100cqi - 2rem);min-width:0}
</style>
