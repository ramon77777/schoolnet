# SCHOOLNET V8 — S4-D.3 / Maquette de bulletin scolaire (SPÉCIMEN)

**30 novembre 2026 — conception visuelle sans données réelles, sans génération, sans publication.**

## Objectif

Permettre au responsable d'établissement de discuter et valider **la forme**
du futur bulletin scolaire V2 avant toute implémentation métier de génération,
signature, archivage ou publication.

## Livrable

Page autonome /app/school/report-specimen (role school_admin, comme S4-D.2),
avec accès depuis /app/school/report-readiness, le menu et le dashboard.
L'interface est responsive : tableau de matières sur écran large,
cartes de matières sur téléphone.

La maquette reprend l'organisation envisagée :
- identification **fictive** de l'établissement et de l'élève ;
- année scolaire et trimestre **illustratifs** ;
- matières indicatives, coefficients, moyennes /20 et points pondérés ;
- appréciation par matière et appréciation générale ;
- emplacement du rang (non calculé), décision du conseil (non renseignée) ;
- espaces signatures professeur principal / direction / parent ou tuteur ;
- marquage visible SPÉCIMEN / DOCUMENT NON OFFICIEL / NE PAS UTILISER.

Deux simulations sont proposées :
1. **Complet** : notes fictives cohérentes, total coefficient 17,
   points pondérés 234,50, moyenne fictive 13,79 /20.
2. **Incomplet** : une moyenne fictive manquante, points totaux
   et moyenne générale **non calculables**, et non assimilés à zéro.

Le zéro explicite est distinct d'une note absente ; les tests couvrent
ce cas. Les matières sont **illustratives uniquement** et ne sont pas
une liste approuvée pour la 6e en Côte d'Ivoire. Aucune matière n'est
importée dans le référentiel SCHOOLNET.

## Frontières strictes

- Pas de client Supabase, RPC, requêtes réseau, données Auth,
  classe/élève réel ou résultat S4-C.3-C.
- Aucune création de bulletin \`public.report_cards\` V1.
- Pas de PDF, d'impression applicative, de numéro officiel, de signature
  électronique, de QR de vérification, de classement, de publication ou de
  mise à disposition aux parents/élèves.
- Aucun SQL, aucune migration, aucun déploiement Vercel, aucun
  changement \`main\`.
- Le design n'est **pas présenté comme une homologation réglementaire**.

## Validations et suite

À valider avec le propriétaire : champs administratifs définitifs,
matières/coefficient selon programme approuvé, règles d'arrondi,
d'appréciation, de rang, décision du conseil, signataires et
responsabilités de visa.

**L'application du vrai moteur** ne débutera qu'après la configuration
des programmes scolaires S4-C.3-C, la recette des calculs, les GO SQL
et une autorisation distincte de génération/publication.

Cette branche est dérivée de **PR #76 / S4-D.2** (stacked PR, pas une fusion
sur \`main\`) ; PR #74 matières locales et PR #75 présences restent
indépendantes. Le chantier de restauration R2 demeure en pause à la
demande du propriétaire.

Workflow : https://github.com/ramon77777/schoolnet/issues/39
