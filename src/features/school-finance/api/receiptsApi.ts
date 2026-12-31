import {financeReleased,financeRpc} from "../lib/financeMode";
import {supabase} from "@/lib/supabaseClient";
import {RECEIPTS_RELEASED} from "../lib/receiptsRelease";
import {isReceiptMeta,verifyReceiptPdf,type ReceiptMeta} from "../lib/receiptPdfModel";
import type {ClaimScope} from "./claimsApi";
import {tariffError} from "./tariffsApi";
type ReceiptScope=ClaimScope&{claim:string;payment:string};
async function rpc(name:string,s:ReceiptScope,extra:Record<string,unknown>={}){
 if(!financeReleased(s.mode,RECEIPTS_RELEASED))throw Error("Module indisponible.");
 const {data,error}=await supabase.rpc(financeRpc(name,s.mode),{p_school:s.school,p_year:s.year,p_claim:s.claim,p_payment:s.payment,...extra});
 if(error)throw error;if(!data||typeof data!=="object"||Array.isArray(data))throw Error("Réponse non confirmée.");return data as Record<string,unknown>;
}
export async function receiptGet(s:ReceiptScope):Promise<ReceiptMeta|null>{const x=await rpc("schoolnet_s7d_get",s);if(x.receipt===null)return null;if(!isReceiptMeta(x.receipt,s.payment,s.mode))throw Error("Reçu non confirmé.");return x.receipt;}
export async function receiptIssue(s:ReceiptScope):Promise<ReceiptMeta>{const x=await rpc("schoolnet_s7d_issue",s,{p_confirmed:true});if(!isReceiptMeta(x,s.payment,s.mode))throw Error("Reçu non confirmé.");return x;}
export async function receiptDownload(s:ReceiptScope,m:ReceiptMeta):Promise<Blob>{const x=await rpc("schoolnet_s7d_download",s);const {content_type,pdf_base64}=x;if(content_type!=="application/pdf"||typeof pdf_base64!=="string"||!isReceiptMeta(x,s.payment,s.mode)||x.id!==m.id||x.receipt_number!==m.receipt_number||x.sha256!==m.sha256||x.size_bytes!==m.size_bytes)throw Error("Document non confirmé.");return verifyReceiptPdf(pdf_base64,m);}
export function receiptError(e:unknown){if(e&&typeof e==="object"&&"code" in e&&e.code==="PT409")return "Reçu indisponible ou intégrité non confirmée. Actualisez.";if(e&&typeof e==="object"&&"code" in e&&e.code==="22023")return "Le reçu ne peut pas être émis : vérifiez les libellés, caractères et la confirmation.";return tariffError(e);}
