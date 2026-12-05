<script setup lang="ts">
import {computed,ref} from 'vue'
type Item=Record<string,unknown>
const props=defineProps<{kind:string;item:Item;labels:Record<string,string>}>()
const kindTitle:Record<string,string>={subscriptions:'Subscription details',deliveries:'Delivery details',attempts:'Attempt details',custody:'Custody details',controls:'Control record details'}
const field=(v:unknown)=>v===null||v===undefined?'—':typeof v==='string'||typeof v==='number'||typeof v==='boolean'?String(v):'—'
const identityKeys=['subscriptionId','consumerId','producerId','deliveryId','eventId','transportId','attemptId','controlId','correlationId','targetId']
const timeKeys=['acceptedAt','startedAt','finishedAt','occurredAt','payloadRetiredAt']
const evidenceKeys=['clockEvidence','finishEvidence','retirementClockEvidence']
const groups=computed(()=>{
 const keys=Object.keys(props.item)
 return [
  {title:'Identifiers and routing',keys:identityKeys.filter(k=>keys.includes(k))},
  {title:'Record information',keys:keys.filter(k=>!identityKeys.includes(k)&&!timeKeys.includes(k)&&!evidenceKeys.includes(k))},
  {title:'Timing',keys:timeKeys.filter(k=>keys.includes(k))},
 ].filter(group=>group.keys.length)
})
const elapsed=computed(()=>{
 if(props.kind!=='attempts'||typeof props.item.startedAt!=='string'||typeof props.item.finishedAt!=='string')return null
 const start=Date.parse(props.item.startedAt),finish=Date.parse(props.item.finishedAt)
 return Number.isFinite(start)&&Number.isFinite(finish)&&finish>=start?finish-start:null
})
const evidenceRows=computed(()=>{
 const start=props.item.clockEvidence,finish=props.item.finishEvidence
 if(typeof start==='string'&&start.length&&start===finish)return [{label:'Start and finish evidence',value:start,shared:true}]
 return evidenceKeys.flatMap(key=>typeof props.item[key]==='string'&&props.item[key]?[{label:props.labels[key]??key,value:props.item[key] as string,shared:false}]:[])
})
function evidenceType(value:string){
 if(/^desktop-utc-v2:sha256:[a-f0-9]{64}$/.test(value))return 'Desktop UTC v2 · SHA-256'
 if(value.startsWith('synthetic')||value==='fixture')return 'Synthetic fixture evidence'
 return 'Recorded evidence reference'
}
function evidenceBrief(value:string){
 const digest=/^desktop-utc-v2:sha256:([a-f0-9]{64})$/.exec(value)?.[1]
 return digest?digest.slice(0,8)+'…'+digest.slice(-6):value.length>32?value.slice(0,16)+'…'+value.slice(-8):value
}
const notice=ref('')
async function copy(value:unknown,label:string){
 try{await navigator.clipboard.writeText(field(value));notice.value=label+' copied.'}
 catch{notice.value='Copy unavailable. Select the full value instead.'}
}
</script>
<template>
 <section class="record-inspection" :aria-label="kindTitle[kind]??'Record details'">
  <header class="record-heading"><h3>{{ kindTitle[kind]??'Record details' }}</h3><span v-if="elapsed!==null" class="record-elapsed"><span class="record-muted">Elapsed (UTC timestamps)</span><strong>{{ elapsed.toLocaleString('en-GB') }} ms</strong></span></header>
  <div class="record-groups">
   <section v-for="group in groups" :key="group.title" class="record-group">
    <h4>{{ group.title }}</h4>
    <dl><div v-for="key in group.keys" :key="key" class="record-field">
     <dt>{{ labels[key]??key }}</dt>
     <dd>
      <time v-if="timeKeys.includes(key)&&typeof item[key]==='string'" :datetime="item[key]">{{ item[key] }}</time>
      <code v-else-if="identityKeys.includes(key)">{{ field(item[key]) }}</code>
      <span v-else>{{ field(item[key]) }}</span>
      <button v-if="identityKeys.includes(key)&&typeof item[key]==='string'&&item[key]" type="button" class="record-copy" :aria-label="'Copy '+(labels[key]??key)" :title="'Copy '+(labels[key]??key)" @click="copy(item[key],labels[key]??key)"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/></svg></button>
     </dd>
    </div></dl>
   </section>
  </div>
  <section v-if="evidenceRows.length" class="record-evidence">
   <h4>Clock evidence</h4>
   <div v-for="entry in evidenceRows" :key="entry.label" class="record-evidence-row">
    <svg class="record-evidence-icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2l8 3v6c0 5-3 8-8 11-5-3-8-6-8-11V5z M9 12l2 2 4-4"/></svg>
    <div class="record-evidence-text"><span>{{ entry.label }}</span><p class="record-muted">{{ evidenceType(entry.value) }} · <code>{{ evidenceBrief(entry.value) }}</code></p><details><summary>Full evidence reference</summary><code class="record-full">{{ entry.value }}</code></details><p v-if="entry.shared" class="record-muted">Start and finish reference the same recorded evidence.</p></div>
    <button type="button" class="record-copy" :aria-label="'Copy '+entry.label" :title="'Copy '+entry.label" @click="copy(entry.value,entry.label)"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/></svg></button>
   </div>
  </section>
  <p class="record-live" role="status" aria-live="polite">{{ notice }}</p>
 </section>
</template>
<style scoped>
.record-inspection{display:grid;gap:1rem;min-width:0;max-width:100%;padding:1rem;background:var(--api-fill-base-default,Canvas);color:var(--api-pen-base-default,CanvasText);border:1px solid var(--api-edge-base-default,GrayText);border-radius:.65rem;font-size:.875rem;white-space:normal;text-align:left}
.record-heading{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:.75rem}.record-heading h3{font-size:1rem;font-weight:650}.record-elapsed{display:flex;align-items:baseline;flex-wrap:wrap;gap:.6rem}.record-elapsed strong{font-size:1.1rem;font-variant-numeric:tabular-nums}.record-muted{color:var(--api-pen-muted-default,CanvasText);font-size:.8rem}
.record-groups{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,16rem),1fr));gap:1rem;align-items:start}.record-group{min-width:0}.record-inspection h4{font-size:.8rem;font-weight:650;margin-bottom:.5rem}.record-group dl{display:grid;gap:.6rem}.record-field{min-width:0}.record-field dt{color:var(--api-pen-muted-default,CanvasText);font-size:.8rem}.record-field dd{display:flex;align-items:center;gap:.25rem;min-width:0;margin:0;min-height:1.5rem}.record-field dd>*{min-width:0;overflow-wrap:anywhere}.record-field code,.record-inspection code{font-family:ui-monospace,monospace;font-size:.8rem;font-weight:400}.record-inspection time{font-variant-numeric:tabular-nums;overflow-wrap:anywhere}
.record-inspection button.record-copy{flex:none;display:inline-flex;align-items:center;justify-content:center;width:2rem;min-width:2rem;height:2rem;min-height:2rem;padding:.25rem;border:1px solid transparent;background:transparent;color:inherit;border-radius:.35rem;cursor:pointer}.record-inspection button.record-copy:hover{background:var(--api-fill-base-hover,Canvas);border-color:var(--api-edge-base-default,GrayText)}.record-inspection svg{width:1.125rem;height:1.125rem;flex:none;fill:none;stroke:currentColor;stroke-width:1.5;stroke-linecap:round;stroke-linejoin:round}.record-inspection :focus-visible{outline:2px solid var(--api-edge-base-focus,currentColor);outline-offset:2px}
.record-evidence{border-top:1px solid var(--api-edge-base-default,GrayText);padding-top:.75rem;min-width:0}.record-evidence-row{display:flex;align-items:flex-start;gap:.6rem;margin-top:.6rem}.record-evidence-icon{margin-top:.15rem}.record-evidence-text{flex:1;min-width:0;overflow-wrap:anywhere}.record-evidence-text>span{font-weight:550}.record-evidence details{margin-top:.3rem;min-width:0}.record-evidence summary{display:list-item;cursor:pointer;text-decoration:underline;font-size:.8rem;width:fit-content;max-width:100%;min-height:24px}.record-full{display:block;overflow-wrap:anywhere;padding:.35rem 0}.record-live:empty{display:none}.record-live{font-size:.8rem;margin:0}
</style>
