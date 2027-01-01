export type OfferAudience = "general" | "discovery" | "learner" | "family" | "school";
export type OfferProposal = {
  slug: string; name: string; amount: number | null; audience: OfferAudience;
  maxLearners: number; months: number; period: string; description: string; features: string[];
  ctaLabel: string; ctaPath: string;
};
// Commercial starting hypotheses. The administrator reviews and publishes them.
export const schoolnetOfferProposals: readonly OfferProposal[] = [
  {
    slug:"decouverte", name:"Découverte", amount:0, audience:"discovery", maxLearners:1, months:1, period:"Gratuit",
    description:"Explorez les ressources publiques et les niveaux proposés par SCHOOLNET.",
    features:["Bibliothèque publique","Présentation des niveaux scolaires","Informations sur l’inscription"],
    ctaLabel:"Explorer la bibliothèque", ctaPath:"/bibliotheque",
  },
  {
    slug:"apprenant-essentiel", name:"Apprenant Essentiel", amount:5000, audience:"learner", maxLearners:1, months:1, period:"par mois / apprenant",
    description:"Un suivi numérique des ressources et activités d’un apprenant, dans les matières confirmées à l’admission.",
    features:["Un compte apprenant et l’accès du parent rattaché","Ressources des cours affectés","Exercices, devoirs et évaluations proposés","Consultation des résultats publiés","Périmètre d’accompagnement convenu avant souscription"],
    ctaLabel:"Préparer une demande", ctaPath:"/aide-inscription",
  },
  {
    slug:"classe-accompagnee", name:"Classe accompagnée", amount:10000, audience:"learner", maxLearners:1, months:1, period:"par mois / apprenant",
    description:"Un accompagnement pour un apprenant avec des enseignants affectés et des séances en direct selon un planning convenu.",
    features:["Ressources et activités des cours affectés","Encadrement par les enseignants affectés","Séances en direct selon le planning confirmé","Matières et volume de séances convenus avant souscription","Résultats publiés accessibles au parent rattaché"],
    ctaLabel:"Préparer une demande", ctaPath:"/aide-inscription",
  },
  {
    slug:"famille-accompagnee", name:"Famille accompagnée", amount:25000, audience:"family", maxLearners:3, months:1, period:"par mois / jusqu’à 3 enfants",
    description:"Un accompagnement familial pour un à trois enfants rattachés au même parent, chacun dans les classes qui lui sont affectées.",
    features:["Un à trois enfants nommément rattachés au même parent","Un compte et un parcours par enfant","Ressources et activités affectées à chaque enfant","Suivi des résultats publiés depuis l’espace parent","Séances en direct selon les plannings convenus pour chaque enfant"],
    ctaLabel:"Préparer une demande familiale", ctaPath:"/aide-inscription",
  },
  {
    slug:"etablissement", name:"Établissement", amount:null, audience:"school", maxLearners:1, months:1, period:"Sur devis",
    description:"Une organisation définie avec chaque établissement partenaire selon ses effectifs, ses classes et ses besoins.",
    features:["Gestion des utilisateurs et des classes","Organisation des années scolaires","Suivi pédagogique selon le périmètre convenu","Accompagnement au démarrage à définir"],
    ctaLabel:"Préparer un partenariat", ctaPath:"/contact",
  },
];

export function isSafeOfferPath(value: string): boolean {
  if (/[\s\\]/.test(value) || [...value].some(c => c.charCodeAt(0)<32 || c.charCodeAt(0)===127)) return false;
  if (value.startsWith("/") && !value.startsWith("//")) return true;
  try { const url = new URL(value); return ["https:","http:"].includes(url.protocol) && !url.username && !url.password; }
  catch { return false; }
}
