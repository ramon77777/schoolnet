# R2.5 opérationnel — raccordement pédagogique (candidat inactif)
30 décembre 2026. Branche existante `feature/schoolnet-v8-r25-config-20261209`.

## Intégration
- Aucun nouveau calcul : l'adaptateur est dérivé de la définition effective de `s4g4_student_projection`, utilise le même noyau `compute_official_general_average_preview` et vérifie leurs empreintes lors de l'installation. L'autorisation passe par le mandat S4G1 et les affectations S4G4. Les notes brutes ne quittent jamais le serveur. Le plafond est **60 matières** (limite du noyau actuel, non 80).
- Un registre opérationnel privé, distinct des anciens bulletins et des spécimens, conserve un dossier par élève/période ; les événements de visa, soumission, retour et approbation sont append-only. Une ancienne appréciation S4G4 est proposée à son auteur, mais son visa reste explicite. Aucun visa ni note créé pour un compte de production.
- Un visa par matière, rattaché au professeur effectivement affecté, à l'affectation, au résultat et à la preuve des évaluations. Si le résultat arrondi ne bouge pas mais qu'une source change, le visa est périmé. Comparaison optimiste des empreintes, verrou de dossier, session encore valide. Un enseignant ne voit que sa matière ; le principal peut soumettre après complétude ; un responsable local distinct approuve ou retourne.
- Le circuit conserve la projection comme prévisualisation : une approbation pédagogique n'est PAS encore un PDF officiel ni une publication. L'étape PDF, identité, classement, présence, conseil, publication et révocation de la famille doit reprendre l'instantané validé, vérifier de nouveau les sources et les habilitations avant diffusion. Réouverture d'un dossier déjà approuvé à intégrer dans ce circuit. Les modifications des sources historiques ne prennent pas le verrou du nouveau dossier ; la requalification de source à la publication est indispensable.
- Le garde refuse les années non habilitées, un programme non approuvé, les élèves sans inscription/affectation officielle unique, les affectations invalides et tout conflit R2/R25 historique. Une seule affectation effective par matière (enseignants différents autorisés) ; co-enseignement simultané n'est pas encore géré.
- Aucun GRANT d'accès opérationnel, aucune année habilitée, aucune migration automatique ; le wrapper public est invoker, la fonction d'entrée est dans un schéma dédié non exposé.

## RPC candidate (fermée)
`public.schoolnet_r25_operational_pedagogy` avec p_action, p_school, p_year, p_class, p_period, p_student ; p_subject pour read_subject/visa ; p_expected_digest = subject.writeDigest pour visa, sourceDigest pour submit/approve ; p_expected_event = reviewEventId (null tant que draft) ; p_body pour visa/submit/return.
- read_subject : aperçu de la matière et suggestion d'appréciation, reviewEventId.
- visa : appréciation confirmée par l'enseignant lui-même.
- read_dossier : projection, visas valides, digest, état et instantané de la dernière décision.
- submit : synthèse du principal ; retour possible par le responsable.
- approve : responsable distinct et source identique à la soumission.
L'UI existante doit être raccordée à ce contrat au prochain lot avec les sélecteurs déjà présents, sans route publique avant activation.

## Qualification
27 assertions réussies dans le bac à sable Supabase (transaction intégralement annulée). Deux élèves, trois matières, deux enseignants, mêmes fonctions de calcul et de contrôle que la production. Comparaison exacte entre projection officielle et adaptateur sur la fixture ; moyenne pondérée 14,67/20. Contrôles RLS/ACL, session révoquée, isolation d'établissement et de matière, refus des accès famille, visa périmé même sans changement de moyenne, impossibilité d'une approbation par le principal, retour puis soumission révisée, immutabilité, ancien dossier et registre inchangés.
Il ne s'agit pas de recette HTTP/JWT signée ni de recette navigateur : les fonctions Auth réelles sont testées avec sessions et claims synthétiques en transaction ; les tables assessments/submissions absentes du bac à sable sont des structures minimales de recette. Aucun résultat de recette ne certifie une restauration complète de production.
Le fichier tests/qualification-rollback.sql est autonome pour CE bac à sable, jamais pour production ; il utilise les fixtures isolées antérieures et les fonctions effectives de production (définitions, aucune donnée). Le fichier de garde précédent reste dans le parent et le nouveau script du dossier pedagogy doit le remplacer, pas être installé en double. Supprimer les fixtures si une exécution hors transaction a été réalisée ; la recette normale fait ROLLBACK.

## Collège Test Code Auto (données réelles lues)
2026–2027 : T1 a 1 programme approuvé et 1 dossier historique ; T2 a 0 programme approuvé et 0 dossier. Aucun changement effectué sur les inscriptions ou les notes. Le T2 devra être configuré/validé par le responsable et complété avec de vraies évaluations. La restauration indépendante G3 demeure un verrou explicite de mise en service.
