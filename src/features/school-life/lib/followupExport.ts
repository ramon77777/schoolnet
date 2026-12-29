export const METRIC_LABELS={
 dossiers:"Dossiers dans le périmètre",submitted:"Dossiers à prendre en charge",owned:"Dossiers attribués",
 instruction:"Instruction",proposed:"Propositions en attente",accepted:"Décisions retenues",rejected:"Décisions non retenues",
 appeals_pending:"Contestations en cours",appeals_reviewed:"Avis internes enregistrés",
 notifications_published:"Informations non retirées",notifications_read:"Consultations historisées",notifications_withdrawn:"Informations retirées",
 tasks_open:"Rappels ouverts",tasks_today:"Rappels pour aujourd’hui",tasks_overdue:"Rappels en retard",tasks_done:"Rappels terminés",tasks_cancelled:"Rappels annulés",
 journal_anomalies:"Dossiers présentant un écart de journal",
} as const;
export type Metrics=Record<keyof typeof METRIC_LABELS,number>;
export function validatedMetrics(v:unknown):v is Metrics{
 if(!v||typeof v!=="object"||Array.isArray(v))return false;
 return Object.keys(METRIC_LABELS).every(k=>{const x=(v as Record<string,unknown>)[k];return typeof x==="number"&&Number.isSafeInteger(x)&&x>=0;});
}
// Strict allowlist: no rows, names, IDs, free text, reasons, formula cells or school names.
export function aggregateCsv(asOf:string,metrics:Metrics){
 if(!/^\d{4}-\d{2}-\d{2}$/.test(asOf)||!validatedMetrics(metrics))throw new Error("Synthèse non confirmée.");
 return "\uFEFFDate de référence;"+asOf+"\r\nIndicateur;Valeur\r\n"+
  (Object.keys(METRIC_LABELS) as (keyof Metrics)[]).map(k=>METRIC_LABELS[k]+";"+metrics[k]).join("\r\n")+"\r\n";
}
