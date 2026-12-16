# SCHOOLNET V8 — R2.5-G.1 — Dossier directeur de livraison contrôlée
**15 décembre 2026 | Préparation approuvée | Aucun GO hébergé**

## 1. Décision et périmètre

Le propriétaire autorise G.1 uniquement. Ce dossier documente une version qualifiée, non livrée. Le commit de référence du code est `b9e528ad9fcf42b3d0df7d4d2c24bf20e47ad99d`, arbre Git `9707d22033543667b2e2869bec3f7dbfcb876057`; base principale `5da98dd5c139f9bf31a7facd2e89b11705b0db65`. Branche `feature/schoolnet-v8-r25-config-20261209`. Comparaison avant G.1 : 70 commits d'avance, aucun retard, 197 fichiers ajoutés, 5 modifiés, 0 supprimé (1 218 fichiers dans le candidat). Les migrations officielles, les fonctions sous supabase/functions et supabase/config.toml sont identiques à main. Ne pas confondre le commit documentaire G.1 avec le code qualifié : toute modification ultérieure hors dossier nécessite revue de diff et requalification adaptée, notamment les futurs paquets SQL/Edge et le verrou d'activation.

Le manifeste compagnon [SCHOOLNET_V8_R25G1_DELIVERY_MANIFEST_2026-12-15.json](./SCHOOLNET_V8_R25G1_DELIVERY_MANIFEST_2026-12-15.json) fixe les chemins et identifiants de blobs Git des 36 propositions SQL, des 10 sources Edge/PDF, des dépendances historiques et des points d'entrée. Il fixe les six preuves CI et les empreintes SHA-256 des manifestes npm. Aucun secret, dump, identifiant scolaire nominatif ou fichier Storage réel n'est versé à GitHub.

## 2. Preuves de qualification et limites

| Suite | Preuve sur le SHA de référence |
|---|---|
| Noyau R25 | [49502623006](https://github.com/ramon77777/schoolnet/actions/runs/49502623006), 13/13, dont quatre Auth/PostgREST/Storage/Edge réels sur Supabase jetable en modes simplifié/avancé, R1→R2 et R2→R3, conservation des octets et 14 ensembles historiques |
| Super Admin | [49502623087](https://github.com/ramon77777/schoolnet/actions/runs/49502623087), 7 groupes |
| Administration scolaire | [49502623027](https://github.com/ramon77777/schoolnet/actions/runs/49502623027), 7 groupes |
| Enseignant | [49502623169](https://github.com/ramon77777/schoolnet/actions/runs/49502623169), 4 tests + 8 groupes |
| Parent / Élève | [49502623017](https://github.com/ramon77777/schoolnet/actions/runs/49502623017), 4 tests + 5 groupes |
| Audit final | [49502623174](https://github.com/ramon77777/schoolnet/actions/runs/49502623174), 4 jobs réussis dont le job de propositions devenu non applicable ; 238 contrats historiques, 58 R25 dans le noyau, lint/build, navigateurs historiques et dépendances, npm complet/production 0 |

21/21 jobs CI ont conclu success (20 jobs de qualification exécutés et un job de propositions non applicable). 304 tests Node comptabilisés dans les quatre groupes frontend/fixture, sans additionner artificiellement les assertions SQL. 36 captures navigateur examinées dans le cadre F.3-F ; aucun défaut bloquant rapporté, pages pédagogiques mobiles longues. Les navigateurs emploient les composants React réels avec transport fictif ; les quatre recettes HTTP réelles emploient un Supabase jetable, non le serveur hébergé. L'audit npm à zéro ne prouve pas l'absence universelle de vulnérabilité. Le verrou npm adopté est identique octet pour octet au candidat C testé (SHA-256 dans le manifeste).

## 3. Inventaire SQL : ordre observé en CI, non exécutable en production

Les fichiers restent sous supabase/proposals et portent CANDIDATE_ONLY. La séquence suivante est reconstituée à partir des scripts de recette épinglés dans le manifeste. **Ce n'est pas encore un ordre de migration hébergée approuvé.** Les scripts CI préparent un schéma historique partiel, créent des données fictives, ouvrent temporairement des droits et adaptent uniquement les copies locales des bundles ; aucune de ces opérations de fixture ne doit être transférée en production.

| N° CI | Groupe | Proposition SQL (suffixe _CANDIDATE_ONLY.sql) |
|---:|---|---|
| 1 | Configuration et pédagogie | `r25b_publication_configuration` |
| 2 | Configuration et pédagogie | `r25c2b2a_pedagogical_source` |
| 3 | Configuration et pédagogie | `r25c2b2b_pedagogical_writers` |
| 4 | Configuration et pédagogie | `r25f1a_scope_admin` |
| 5 | Configuration et pédagogie | `r25f1b1_scope_discovery` |
| 6 | Configuration et pédagogie | `r25f2a_pedagogical_api` |
| 7 | Configuration et pédagogie | `r25f2b2_appreciations` |
| 8 | Configuration et pédagogie | `r25f2c1_revision_submission` |
| 9 | Configuration et pédagogie | `r25f2c2a_revision_approval` |
| 10 | Configuration et pédagogie | `r25f2c2b_revision_ui` |
| 11 | Circuit de publication et PDF révisés | `r25c1_publication_binding` |
| 12 | Circuit de publication et PDF révisés | `r25c2a_pending_publication` |
| 13 | Circuit de publication et PDF révisés | `r25c2b1_final_publication` |
| 14 | Circuit de publication et PDF révisés | `r25c2b2c_scoped_pdf_publication` |
| 15 | Circuit de publication et PDF révisés | `r25f2c2a_revision_publication_fence` |
| 16 | Circuit de publication et PDF révisés | `r25e2a_pdf_worker` |
| 17 | Circuit de publication et PDF révisés | `r25f2c2c1_revision_pdf_foundations` |
| 18 | Circuit de publication et PDF révisés | `r25f2c2c2_revision_pdf_service` |
| 19 | Circuit de publication et PDF révisés | `r25f2c2c3a_revision_publication_kernel` |
| 20 | Réouverture et republication | `r25f2c3a_post_approval_reopen` |
| 21 | Réouverture et republication | `r25f2c3b_post_approval_resubmit` |
| 22 | Réouverture et republication | `r25f2c3c_reopening_api` |
| 23 | Réouverture et republication | `r25f3a_republication_pdf_fence` |
| 24 | Administration du circuit | `r25f1a_circuit_admin` |
| 25 | Administration du circuit | `r25f2c2c3b_revision_admin_circuit` |
| 26 | Familles, commandes et découverte | `r25c3a_family_access` |
| 27 | Familles, commandes et découverte | `r25d2a_operator_command` |
| 28 | Familles, commandes et découverte | `r25f2c2c3a_revision_publication_controls` |
| 29 | Familles, commandes et découverte | `r25f2c2c3b_revision_operator_controls` |
| 30 | Familles, commandes et découverte | `r25f2c2c3b_revision_family_access` |
| 31 | Familles, commandes et découverte | `r25c3b1_family_api` |
| 32 | Familles, commandes et découverte | `r25f1a_family_admin` |
| 33 | Familles, commandes et découverte | `r25f1b1_family_discovery` |
| 34 | Familles, commandes et découverte | `r25f2c2c3b_revision_family_discovery` |
| 35 | Familles, commandes et découverte | `r25d2b1_operator_api` |
| 36 | Familles, commandes et découverte | `r25f2c2c3b_revision_operator_api` |

Points de vigilance : le fichier pédagogique F2A précise une mise en service après C2B2C alors que sa définition fermée intervient plus tôt dans la recette ; F2C3C définit aussi un lecteur de circuit dont la base est installée ultérieurement en CI. L'ordre définitif devra être validé contre toutes les dépendances et le catalogue complet, sans appeler les fonctions intermédiaires. Les anciennes propositions S4G6C et les migrations historiques servent de prérequis à comparer, jamais de fichiers à rejouer automatiquement. Les guards des writers comparent des définitions de CHECK historiques exactes et exigent un registre R25 vide. Des contraintes et fonctions historiques sont élargies/remplacées pour les lignes marquées R25, pas seulement des objets nouveaux : contrôler définitions, données et invariants NULL-marker avant/après. Pas de concaténation naïve dans une transaction unique : plusieurs candidats ont leurs propres BEGIN/COMMIT. Un échec peut laisser les étapes précédentes commitées. G.4 doit produire le plan transactionnel/registre de checkpoints, le paquet dormant exact et une recette de reprise sur état partiellement installé, avec un outil et une version vérifiés. Pas de migration repair, db push, reset lié, suppression CASCADE, neutralisation des CHECK ou des triggers en production.

## 4. Services Edge : paquetage distinct, fermé avant activation

| Slug exact | Sources | Verrou serveur initial |
|---|---|---|
| schoolnet-r25-family-download | index.ts, familyDownload.mjs, familyIO.mjs | SCHOOLNET_R25_FAMILY_ENABLED=false |
| schoolnet-r25-publication | index.ts, publication.mjs, publicationIO.mjs | SCHOOLNET_R25_PUBLICATION_ENABLED=false |
| schoolnet-r25-pdf-preparation | pdfPreparationIndex.ts → index.ts, publication.mjs, pdfPreparation.mjs, pdfPreparationIO.mjs, renderer professionnel | SCHOOLNET_R25_PDF_PREPARATION_ENABLED=false |

Les dix fichiers sources uniques sont épinglés. Le troisième bundle nécessite la relocation exacte de l'import du renderer déjà effectuée dans la variante fermée CI ; les autres octets doivent rester identiques. Construire plus tard les trois bundles déployables dans une étape isolée, comparer leurs SHA-256 et qualifier les packages exacts avec verify_jwt=true, contrôles du JWT original et session active, origine/projet officiels exclusivement, refus méthode/origine/acteur inappropriés. Ne jamais livrer les variantes local-qa, substituer une cible, utiliser --no-verify-jwt ou écraser les fonctions V1/R2 existantes. Vérifier collisions de slugs, config réelle, contraintes de clés Auth et limites runtime. Les clés service_role restent uniquement côté serveur. Ne pas publier de valeurs de secrets. Les trois flags doivent rester faux/absents lors de l'installation dormante. Le frontend exige en plus SCHOOLNET_R25_RELEASED=false jusqu'à GO activation ; le passage true n'est pas une mesure de sécurité backend.

Le bucket historique utilisé est schoolnet-v2-pilot-private-pdf. La préparation exige private, limite 1 048 576 octets et type application/pdf exclusivement. Ne pas changer sa configuration pour satisfaire artificiellement le candidat : contrôler d'abord les métadonnées et les usages historiques. Chemins R25 versionnés, pas de réécriture d'un ancien PDF. Vérifier les politiques, droits directs Storage, métadonnées et empreintes. Aucun accès public, aucun droit automatique lors d'une republication.

## 5. Découpage et autorisations obligatoires

| Étape | Action et preuve de sortie | GO |
|---|---|---|
| G.1 | Dossier documentaire + manifeste épinglé ; aucune opération hébergée | Accord reçu |
| G.2 | Préflight strictement READ ONLY : état réel Supabase et Vercel, catalogues, ACL, historiques, collision, capacités de sauvegarde | À demander séparément |
| G.3 | Sauvegardes privées DB et Storage, empreintes, restauration indépendante pertinente et récupération vérifiée | Accord dédié, pas de nouveau service payant sans accord |
| G.4 | Préparer le paquet SQL dormant et son registre de checkpoints, vérifications avant/après ; produire et qualifier bundles Edge fermés et plan de grants/revokes exact ; répéter sur cible isolée compatible | Accord préparation, aucun SQL hébergé |
| G.5 | Installer SQL dormant sur cible précisément identifiée, arrêt au premier écart ; postflight sans ouverture de droits | GO SQL distinct après G.2–G.4 |
| G.6 | Déployer seulement les trois bundles fermés et vérifier versions/JWT/refus ; aucun secret activant ni ACL nouvelle | GO Edge distinct |
| G.7 | Fusionner version exacte et déployer frontend dormant, contrôler V1/R1/R2 et login | GO fusion et GO déploiement distincts, vérifier automatisme Vercel AVANT merge |
| G.8 | Activation progressive et nominative : liste fermée des grants RPC et workers, flags Edge, frontend release, mandat/dossier/durée distincts, aucun accès automatique | GO séparé pour ACL, flags, frontend et décisions métier |
| G.9 | Recette réelle limitée, retrait/fermeture explicites selon accord et bilan, surveillance des logs agrégés | GO recette réelle ; livraison après validation propriétaire |

Ce découpage G.2–G.9 est une proposition d'organisation de G, non une autorisation d'exécution ni une renumérotation des lots antérieurs. En G.2, relever la branche principale et le déploiement en service, l'association repo/projet, l'automatisme de production (vercel.json ferme la branche candidate, pas nécessairement main), version PostgreSQL/plan, schémas exposés Data API (ne pas exposer schoolnet_private ou schoolnet_pdf_worker_private), historique de migrations Git/distant, relations/colonnes/types/constraints/triggers/RLS/ACL existants, routines signatures/definers/search_path/grants et collisions R25, configuration privée Storage, inventaire de métadonnées agrégé, fonctions existantes et verify_jwt, présence des trois flags seulement comme état masqué, disponibilité de restauration. Ne pas lire les secrets, les octets PDF, des listes d'élèves ni des identifiants individuels ; résultat sous forme de comptes et écarts de catalogue. Si une information n'est accessible que dans un dashboard, le signaler sans inventer de résultat.

## 6. Sauvegarde et récupération : blocage avant toute écriture

Les rapports historiques du 30/11 et 08/12 ne prouvent pas une restauration actuelle du projet. Les anciennes sauvegardes brutes ont rencontré OBJECT_ALREADY_PRESENT/BUILTIN_SCHEMA sur une cible déjà initialisée ; ne pas répéter ce procédé ni supprimer les schémas gérés. L'historique de migrations avait des écarts : les chiffres anciens ne décrivent pas l'état d'aujourd'hui. Confirmer les capacités du plan en G.2, les méthodes d'export réellement disponibles, puis en G.3 retenir une sauvegarde DB récente compatible, incluant schéma, données et rôles nécessaires, avec contrôle de catalogue, empreintes, comptages et restauration sur cible séparée. Prévoir la vérification des services Auth, références, sessions et accès, pas seulement l'import SQL. Conserver les anciennes archives sans les écraser. Sauvegarder séparément les octets Storage concernés avec liste privée, tailles, SHA-256 et cohérence des références ; les backups DB ne contiennent pas ces octets. Les scripts privés existants peuvent être réutilisés après revue de leurs limites et de l'outillage, uniquement sous contrôle du propriétaire. Aucune sauvegarde dans GitHub ou ChatGPT, aucune transmission de chaîne de connexion ou clé. Si le plan/connecteur ne permet pas une récupération suffisante, STOP : proposer une voie privée autorisée et prouvable, sans promesse de restauration complète ou achat automatique. Aucune commande PC maintenant.

En cas d'échec avant activation : maintenir frontend et flags fermés, garder anciens services/déploiement intacts, annuler la transaction en cours, comparer les checkpoints et ne pas rejouer un script déjà commité. Retour arrière SQL éventuel à préparer et tester en G.4 contre le catalogue de départ et les dépendances réelles ; ne pas réutiliser le script de désinstallation vide R2 comme s'il couvrait R25. Ne pas faire de drop automatique de tables modifiées ou anciennes. Après activité : ne jamais effacer événements, révisions, visas, autorisations ou PDF historiques. Si incident, arrêter les nouvelles actions selon procédure approuvée, retirer/révoquer/fermer par commandes de gouvernance explicites dans l'ordre approprié, préserver les preuves, couper les droits exacts et flags concernés ; rollback frontend/Edge seulement avec GO et vérification de coexistence. Un retrait ne rappelle pas les copies déjà téléchargées. Une restauration DB complète peut écraser des écritures contemporaines ; elle nécessite décision propriétaire, fenêtre de maintenance, plan de récupération des données et contrôle Storage/Auth. Aucune restauration automatique.

## 7. Recette finale limitée et critères de STOP

R25 est encore un **spécimen non officiel à périmètre nominatif**, pas une généralisation à tous les établissements ou matières. Le code qualifié impose notamment 1–2 matières par périmètre, des fenêtres bornées (premier périmètre à vérifier, durée maximale actuelle 7 jours) et R1–R50. Ne pas lever ces limites dans une migration de livraison. Avant G.8 vérifier une école/dossier et comptes réels explicitement approuvés, professeur principal et approbateur distincts, mode simplifié/avancé conformément à la séparation des rôles, parent lié et élève correspondant. Aucune création de comptes ou attribution en G.1.

Postflight : comparer définitions et comptages préflight, absence de modification des lignes historiques et droits V1/R1/R2, RLS sur tables exposées et privées nouvelles, absence d'accès direct tables/RPC privilégiées pour rôles non autorisés et PUBLIC, wrappers publics SECURITY INVOKER, portes privées DEFINER à search_path fermé, contrôles session/école/acteur, ACL service_role limitées aux workers exacts ; vérifier privilèges par défaut et Data API. Les grants temporaires de CI ne sont pas un script de production. La recette doit couvrir notes zéro/absence, appréciations et conseil, visa, soumission/approbation, PDF et empreinte, publication, refus inter-école et acteur non mandaté, droits nominatifs séparés, retrait, correction et republication avec nouveaux droits, non-régression des anciens services et conservation des preuves. Ne déclencher aucune action réelle sans validation du dossier et des acteurs. STOP si SHA divergent, catalogue ou contraintes inattendus, droits plus ouverts, restauration non prouvée, impact historique, rôle ambigu, anomalie d'intégrité, collision Edge, erreur partielle ou perte de contrôle du déploiement.

## 8. Sources et décision G.1

Sources projet : scripts de recette épinglés, dossiers R25F3F, R25F3A, R25F2C3C, R25F1A, R2_DORMANT_RECOVERY, R2_ACTOR_ROSTER et PRIVATE_BACKUP du dépôt. Documentation Supabase consultée : https://supabase.com/docs/guides/platform/backups et https://supabase.com/docs/guides/functions/function-configuration ; le changelog public n'a pas pu être ouvert, le recontrôler avant exécution d'une opération de plateforme.

**G.1 préparé ; G.2 en attente d'accord distinct.** Aucun accès hébergé durant G.1. Pas de paquet d'installation final, aucun SQL appliqué, aucune sauvegarde déclenchée, aucun Edge déployé, aucun merge, aucun déploiement Vercel ni activation. Les preuves de qualification restent attachées au commit de code `b9e528ad9fcf42b3d0df7d4d2c24bf20e47ad99d`. Le dossier seul n'autorise aucune écriture.
