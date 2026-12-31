import type {LocalSchoolClass, SchoolClassCatalog} from "@/features/schools/lib/schoolClassesApi";
import type {Scope, TariffPreparationContext} from "../api/tariffsApi";

// The catalog lists global years/levels; only classes belonging to this
// school and year establish which levels are relevant to this preparation.
export function preparationLevels(catalog:SchoolClassCatalog, classes:LocalSchoolClass[], year:string){
 const ids=new Set(classes.filter(c=>c.school_id===catalog.school_id&&c.school_year_id===year).map(c=>c.level_id));
 return catalog.levels.filter(l=>ids.has(l.id));
}
export function preparationYear(catalog:SchoolClassCatalog, selected:string){
 return catalog.school_years.find(y=>y.id===selected)?.id
  ??catalog.school_years.find(y=>y.is_current)?.id
  ??catalog.school_years[0]?.id??"";
}


export function tariffPreparationLevels(catalog:TariffPreparationContext,scope:Scope){
 const ids=new Set(catalog.scopes.filter(s=>s.school===scope.school&&s.year===scope.year).map(s=>s.level));
 return catalog.levels.filter(l=>ids.has(l.id));
}
export function tariffPreparationSelection(catalog:TariffPreparationContext,selected:Scope):Scope{
 const school=catalog.schools.some(s=>s.id===selected.school)?selected.school:catalog.schools[0]?.id??"";
 const year=catalog.years.some(y=>y.id===selected.year)?selected.year:catalog.years.find(y=>y.is_current)?.id??catalog.years[0]?.id??"";
 const scoped={mode:"REAL" as const,school,year,level:""};
 const levels=tariffPreparationLevels(catalog,scoped);
 return {...scoped,level:levels.some(l=>String(l.id)===selected.level)?selected.level:String(levels[0]?.id??"")};
}
export function tariffPreparationRights(catalog:TariffPreparationContext,scope:Scope){
 const pair=catalog.scopes.find(s=>s.school===scope.school&&s.year===scope.year&&String(s.level)===scope.level);
 const canEdit=!!pair&&catalog.years.some(y=>y.id===scope.year&&y.is_current);
 return {canEdit,canPublish:canEdit&&pair?.suspended!==true,scopeOpen:pair?.open===true,suspended:pair?.suspended===true};
}
