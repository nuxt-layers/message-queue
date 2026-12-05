/** MQ-owned constraints. A host registers these declarations in Configuration and
 * passes an authorised effective snapshot; no direct Configuration package dependency. */
export const messageQueueSettingBounds = {
 maxClaimBytes:{min:1024,max:262144,default:262144},
 maxFanout:{min:1,max:100,default:100},
 maxActiveDeliveries:{min:1,max:10000,default:10000},
 maxCustody:{min:1,max:100000,default:100000},
 maxAttempts:{min:1,max:5,default:5},
 maxReplays:{min:0,max:3,default:3},
 retryBaseSeconds:{min:1,max:60,default:5},
 retryMaxSeconds:{min:1,max:300,default:300},
 retentionDays:{min:0,max:36500,default:0}
} as const;
export type PolicyKey=keyof typeof messageQueueSettingBounds;
export type MessageQueuePolicy=Readonly<Record<PolicyKey,number>>;
export const messageQueuePolicyKeys=Object.keys(messageQueueSettingBounds) as PolicyKey[];
export const messageQueueConfigurationKey=(k:PolicyKey)=>'message-queue.'+k.replace(/[A-Z]/g,c=>'-'+c.toLowerCase());
export const messageQueueConfigurationKeys=messageQueuePolicyKeys.map(messageQueueConfigurationKey);
export function validMessageQueuePolicy(value:unknown):value is MessageQueuePolicy {
 if(typeof value!=='object'||value===null||Array.isArray(value))return false;
 const candidate=value as Record<string,unknown>;
 if(Object.keys(candidate).length!==messageQueuePolicyKeys.length)return false;
 if(!messageQueuePolicyKeys.every(k=>Object.hasOwn(candidate,k)&&typeof candidate[k]==='number'&&Number.isSafeInteger(candidate[k])&&(candidate[k] as number)>=messageQueueSettingBounds[k].min&&(candidate[k] as number)<=messageQueueSettingBounds[k].max))return false;
 return (candidate.retryBaseSeconds as number)<=(candidate.retryMaxSeconds as number);
}
/** Missing or invalid effective values fail closed. No fallback from an unavailable Configuration read. */
export function messageQueuePolicyFromConfiguration(values:Readonly<Record<string,unknown>>):MessageQueuePolicy|null {
 const result=Object.fromEntries(messageQueuePolicyKeys.map(k=>[k,values[messageQueueConfigurationKey(k)]]));
 return validMessageQueuePolicy(result)?Object.freeze(result):null;
}
