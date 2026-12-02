import {isRecord,isUuid} from "./pedagogicalBulletinDraftModel.ts";
import {type PedagogicalCase} from "./pedagogicalBulletinLabModel.ts";
export type HostedPdfControls={caseId:string;version:number;documentRevision:number;state:string;sourceReady:boolean;canPrepare:boolean;canPreview:boolean;canVisa:boolean;visaAt:string|null;pdf:{sha256:string;bytes:number;preparedAt:string;objectValid:boolean}|null};
const date=(v:unknown):v is string=>typeof v==="string"&&Number.isFinite(Date.parse(v));
const exact=(v:Record<string,unknown>,keys:string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
export function isHostedPdfControls(v:unknown,row:PedagogicalCase):v is HostedPdfControls{
 if(!isRecord(v)||!exact(v,["caseId","version","documentRevision","state","sourceReady","canPrepare","canPreview","canVisa","visaAt","pdf"])
 ||!isUuid(v.caseId)||v.caseId!==row.caseId||v.version!==row.version||v.documentRevision!==row.documentRevision||v.state!==row.state
 ||![v.sourceReady,v.canPrepare,v.canPreview,v.canVisa].every(b=>typeof b==="boolean")||!(v.visaAt===null||date(v.visaAt)))return false;
 const p=v.pdf;
 if(p!==null&&(!isRecord(p)||!exact(p,["sha256","bytes","preparedAt","objectValid"])||typeof p.sha256!=="string"||!/^[0-9a-f]{64}$/.test(p.sha256)
 ||typeof p.bytes!=="number"||!Number.isSafeInteger(p.bytes)||p.bytes<500||p.bytes>1048576||!date(p.preparedAt)||typeof p.objectValid!=="boolean"))return false;
 if(v.sourceReady&&v.state!=="approved"||v.canPrepare&&(!v.sourceReady||p!==null)||v.canPreview&&(!v.sourceReady||!p||!p.objectValid)
 ||v.canVisa&&(!v.canPreview||v.visaAt!==null)||v.visaAt!==null&&(!v.canPreview||v.canVisa))return false;
 return true;
}
