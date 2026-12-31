import type {FinanceMode} from "./financeMode";
export type ReceiptMeta={id:string;payment_id:string;receipt_number:string;issued_at:string;renderer_version:"S7D_PDF_V1"|"S7I_PDF_TEST_V1"|"S7R_PDF_REAL_V1";size_bytes:number;sha256:string};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function isReceiptMeta(x:unknown,payment:string,mode:FinanceMode="TEST"):x is ReceiptMeta{
 if(!x||typeof x!=="object"||Array.isArray(x))return false;const o=x as Record<string,unknown>;
 return typeof o.id==="string"&&uuid.test(o.id)&&o.payment_id===payment&&uuid.test(payment)&&typeof o.receipt_number==="string"&&(mode==="REAL"?(o.renderer_version==="S7R_PDF_REAL_V1"&&/^REC-REAL-\d{10}$/.test(o.receipt_number)):mode==="TEST"&&((o.renderer_version==="S7D_PDF_V1"&&/^REC-SBX-\d{10}$/.test(o.receipt_number))||(o.renderer_version==="S7I_PDF_TEST_V1"&&/^REC-TEST-\d{10}$/.test(o.receipt_number))))&&typeof o.issued_at==="string"&&Number.isFinite(Date.parse(o.issued_at))&&typeof o.size_bytes==="number"&&Number.isSafeInteger(o.size_bytes)&&o.size_bytes>=500&&o.size_bytes<=131072&&typeof o.sha256==="string"&&/^[0-9a-f]{64}$/.test(o.sha256);
}
export async function verifyReceiptPdf(encoded:string,meta:ReceiptMeta):Promise<Blob>{
 if(typeof encoded!=="string"||encoded.length>180000)throw Error("Document non confirmé.");
 const raw=atob(encoded);if(raw.length!==meta.size_bytes||!raw.startsWith("%PDF-1.4")||!raw.endsWith("%%EOF\n"))throw Error("Document non confirmé.");
 const bytes=new Uint8Array(raw.length);for(let i=0;i<raw.length;i++)bytes[i]=raw.charCodeAt(i);
 const digest=await crypto.subtle.digest("SHA-256",bytes.buffer);
 const hash=Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,"0")).join("");
 if(hash!==meta.sha256)throw Error("Intégrité du PDF non confirmée.");
 return new Blob([bytes.buffer],{type:"application/pdf"});
}
