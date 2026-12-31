import type {LocalSchoolClass, SchoolClassCatalog} from "@/features/schools/lib/schoolClassesApi";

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
