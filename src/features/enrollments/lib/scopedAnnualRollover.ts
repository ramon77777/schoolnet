// Lot 5.D-EXT-A — simulation centrale de l'année N+1, sans mutation.
import type { Choice, Group, Register, Registration, Year } from "./schoolYearRecovery";

export const scopeOf = (c: Group): string | null =>
  c.learning_context === "school" && c.school_id ? "school:" + c.school_id :
  c.learning_context === "free_group" && c.school_id === null ? "free_group" :
  c.learning_context === "legacy_unclassified" && c.school_id === null ? "legacy" : null;

const isId = (value: unknown): value is string => typeof value === "string" && value.trim().length > 0;
const validDate = (value: string) => {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const d = new Date(value + "T00:00:00Z");
  return Number.isFinite(+d) && d.toISOString().slice(0,10) === value;
};
const distinct = (values: readonly (string | number)[]) => new Set(values).size === values.length;
const matchesYear = (c: Group, year: Year) => c.school_year === year.name &&
  (c.school_year_id === year.id || (c.school_year_id === null && scopeOf(c) === "legacy"));

export type AnnualLine = {
  row: Registration;
  scope: string;
  sourceClass: Group;
  options: Group[];
  state: "pending" | "invalid" | "choose" | "ready";
  message: string;
};
export type AnnualPlan = {
  source: Year | null; target: Year | null;
  blockers: string[];
  lines: AnnualLine[];
  scopes: { id: string; count: number; ready: number }[];
  overflow: string[];
  complete: boolean;
  canWrite: false;
};

export function prepareScopedAnnualRollover(reg: Register, choices: ReadonlyMap<string, Choice>): AnnualPlan {
  const blockers: string[] = [];
  const {years,classes,levels,enrollments}=reg;
  const ordered=[...years].sort((a,b)=>a.starts_on.localeCompare(b.starts_on));
  const current=ordered.filter(y=>y.is_current);
  const source=current.length===1 ? current[0] : null;
  const target=source ? ordered[ordered.indexOf(source)+1] ?? null : null;
  const result: AnnualPlan = {source,target,blockers,lines:[],scopes:[],overflow:[],complete:false,canWrite:false};
  if (!source || !target || !distinct(years.map(y=>y.id)) || !distinct(years.map(y=>y.name)) ||
      years.some(y=>!isId(y.id)||!isId(y.name)||typeof y.is_current!=="boolean"||!validDate(y.starts_on)||!validDate(y.ends_on)||y.starts_on>=y.ends_on) ||
      ordered.some((y,i)=>i>0&&ordered[i-1].ends_on>=y.starts_on)) {
    blockers.push("Calendrier incohérent ou année suivante non préparée."); return result;
  }
  if (!distinct(classes.map(c=>c.id)) || !distinct(levels.map(l=>l.id)) || !distinct(levels.map(l=>l.order_index)) ||
      levels.some(l=>!Number.isSafeInteger(l.id)||!isId(l.name)||!Number.isSafeInteger(l.order_index)) ||
      classes.some(c=>!isId(c.id)||!isId(c.name)||!scopeOf(c)||!levels.some(l=>l.id===c.level_id)||
        !years.some(y=>matchesYear(c,y)) || (scopeOf(c)==="free_group" &&
          (!Number.isSafeInteger(c.max_students)||Number(c.max_students)<1||Number(c.max_students)>100)))) {
    blockers.push("Catalogue des classes, capacités ou niveaux incomplet."); return result;
  }
  if (!distinct(enrollments.map(e=>e.enrollment_id)) ||
      !distinct(enrollments.map(e=>JSON.stringify([e.student_id,e.school_year_id]))) ||
      enrollments.some(e=>!isId(e.enrollment_id)||!isId(e.student_id)||!isId(e.class_id)||
        !["draft","active","completed","cancelled","withdrawn"].includes(e.status)||
        !classes.some(c=>c.id===e.class_id&&years.some(y=>y.id===e.school_year_id&&matchesYear(c,y))))) {
    blockers.push("Dossier dupliqué, référence ou statut incohérent."); return result;
  }
  if(enrollments.some(e=>e.status==="active"&&e.school_year_id!==source.id))
    blockers.push("Des inscriptions actives hors année courante nécessitent un rapprochement préalable.");
  if(enrollments.some(e=>e.status==="draft"&&e.school_year_id===source.id))
    blockers.push("Des dossiers de l’année source sont encore en brouillon.");
  if(enrollments.some(e=>e.school_year_id===target.id))
    blockers.push("L’année suivante contient déjà des dossiers. Aucun écrasement ni rapprochement automatique.");
  const rows=enrollments.filter(e=>e.status==="active"&&e.school_year_id===source.id);
  if(!rows.length) blockers.push("Aucune inscription active à préparer.");
  const byClass=new Map(classes.map(c=>[c.id,c]));
  const orderedLevels=[...levels].sort((a,b)=>a.order_index-b.order_index);
  const incoming=new Map<string,number>();
  for(const row of rows){
    const origin=byClass.get(row.class_id)!;
    const scope=scopeOf(origin)!;
    const choice=choices.get(row.enrollment_id);
    const line: AnnualLine={row,scope,sourceClass:origin,options:[],state:"pending",message:"Décision explicite requise."};
    if(choice&&choice.decision!=="pending"){
      if(choice.decision==="leave"){
        line.state=choice.classId===""?"ready":"invalid"; line.message=line.state==="ready"?"Départ ou non-réinscription à confirmer.":"Un départ ne comporte pas de classe cible.";
      }else if(choice.decision==="repeat"||choice.decision==="re_enroll"){
        const index=orderedLevels.findIndex(l=>l.id===origin.level_id);
        const expected=orderedLevels[index+(choice.decision==="re_enroll"?1:0)];
        line.options=expected?classes.filter(c=>matchesYear(c,target)&&scopeOf(c)===scope&&c.level_id===expected.id):[];
        if(!expected||!line.options.length){line.state="invalid";line.message="Aucun niveau ou groupe cible compatible à confirmer.";}
        else if(!choice.classId){line.state="choose";line.message="Choisissez la classe cible de ce périmètre.";}
        else if(!line.options.some(c=>c.id===choice.classId)){line.state="invalid";line.message="Classe cible, périmètre ou niveau incompatible.";}
        else{line.state="ready";line.message="Proposition structurelle ; décision et droits à vérifier côté serveur.";incoming.set(choice.classId,(incoming.get(choice.classId)??0)+1);}
      }else{line.state="invalid";line.message="Décision inconnue.";}
    }else if(choice?.classId){line.state="invalid";line.message="Une classe ne vaut pas une décision.";}
    result.lines.push(line);
  }
  if([...choices.keys()].some(id=>!rows.some(e=>e.enrollment_id===id))) blockers.push("Des choix ne correspondent plus au registre.");
  for(const [id,count] of incoming){
    const c=byClass.get(id)!;
    if(scopeOf(c)==="free_group"){
      const occupied=enrollments.filter(e=>e.class_id===id&&["active","draft"].includes(e.status)).length;
      if(occupied+count>Number(c.max_students)) result.overflow.push(id);
    }
  }
  for(const line of result.lines){
    const choice=choices.get(line.row.enrollment_id);
    if(choice&&result.overflow.includes(choice.classId)){line.state="invalid";line.message="Capacité du groupe libre dépassée par les propositions.";}
  }
  result.scopes=[...new Set(result.lines.map(l=>l.scope))].sort().map(id=>({
    id,count:result.lines.filter(l=>l.scope===id).length,ready:result.lines.filter(l=>l.scope===id&&l.state==="ready").length
  }));
  result.complete=blockers.length===0&&result.lines.length>0&&result.lines.every(l=>l.state==="ready");
  return result;
}
