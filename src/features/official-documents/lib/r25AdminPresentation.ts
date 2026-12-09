export const displayName=(v:string|null)=>v?.trim()||"Nom non renseigné";
export const selectLabel=(name:string|null,id:string)=>displayName(name)+" · "+id.slice(-8);
export const inputClass="mt-1 w-full min-w-0 rounded-xl border border-slate-300 bg-white p-3 text-sm";
