export type OfferAudience = "general" | "discovery" | "learner" | "family" | "school";
export type OfferProposal = {
  slug: string; name: string; amount: number | null; audience: OfferAudience;
  maxLearners: number; months: number; period: string; description: string; features: string[];
};
// Commercial starting hypotheses. The administrator reviews and publishes them.
export const schoolnetOfferProposals: readonly OfferProposal[] = [
  {slug:"decouverte",name:"Découverte",amount:0,audience:"discovery",maxLearners:1,months:1,period:"Gratuit",description:"Découvrir SCHOOLNET et ses contenus publics.",features:["Bibliothèque publique","Présentation des niveaux scolaires","Découverte de la plateforme"]},
  {slug:"apprenant-essentiel",name:"Apprenant Essentiel",amount:5000,audience:"learner",maxLearners:1,months:1,period:"par mois / apprenant",description:"Les ressources et activités pédagogiques affectées à un apprenant libre.",features:["Espace apprenant et espace parent lié","Cours et ressources de la classe","Exercices, devoirs et évaluations affectés","Suivi de progression disponible"]},
  {slug:"classe-accompagnee",name:"Classe accompagnée",amount:10000,audience:"learner",maxLearners:1,months:1,period:"par mois / apprenant",description:"Un accompagnement dans une classe libre, selon les matières et le planning confirmés par SCHOOLNET.",features:["Ressources et activités de la classe","Enseignants affectés au niveau validé","Cours en direct selon le planning confirmé","Suivi des résultats par le parent lié"]},
  {slug:"famille-accompagnee",name:"Famille accompagnée",amount:25000,audience:"family",maxLearners:3,months:1,period:"par mois / jusqu’à 3 enfants",description:"Un abonnement familial pour un à trois enfants rattachés au même parent.",features:["Jusqu’à 3 apprenants libres rattachés","Un parcours et un compte par enfant","Cours et activités affectés à chaque enfant","Suivi familial des résultats","Directs selon les plannings confirmés"]},
  {slug:"etablissement",name:"Établissement",amount:null,audience:"school",maxLearners:1,months:1,period:"Sur devis",description:"Une formule définie avec chaque établissement partenaire selon ses besoins.",features:["Espace de gestion de l’établissement","Classes et équipes pédagogiques","Suivi scolaire et documents","Accompagnement au démarrage à convenir"]},
];

export function isSafeOfferPath(value: string): boolean {
  if (/[\s\\]/.test(value) || [...value].some(c => c.charCodeAt(0)<32 || c.charCodeAt(0)===127)) return false;
  if (value.startsWith("/") && !value.startsWith("//")) return true;
  try { const url = new URL(value); return ["https:","http:"].includes(url.protocol) && !url.username && !url.password; }
  catch { return false; }
}
