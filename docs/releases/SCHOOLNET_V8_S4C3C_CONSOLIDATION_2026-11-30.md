# SCHOOLNET V2 — V8 / S4-C.3-C · Consolidation depuis main

**30 novembre 2026 — état : branche de livraison ciblée, en attente de recette et des GO séparés.**

## 1. Référence et provenance du code

Ce travail suit le WORKFLOW DIRECTEUR V8, chapitre 05, et **ne revient pas sur les lots déjà livrés** S2/S3, S4-A, S4-B et S4-C.3-A/B.6.

- Base de livraison : `main` au commit `e2824230e12dcc044f8db6aae3ce2feb2f7a59d6` (dernière livraison S4-C.3-B.6 / PR #38).
- Source des fonctions générales existantes : PR #40–48, particulièrement la branche `feature/schoolnet-s4c3c4-general-averages-ui-20261126` (PR #48).
- Branche de livraison unique : `feature/schoolnet-v8-s4c3c-release-candidate-20261130`, **créée depuis main**, et **non empilée** sur les PR #40–73.
- Le travail de fiche individuelle de PR #61 est conservé dans son historique, mais n'est pas importé avec les PDF et bulletins S4-D : aucun retour sur S4-D pendant la livraison C.3-C.

### Fichiers repris sans recréer leurs fonctions

Le moteur pur `schoolOfficialGeneralAverageMath.ts`, le modèle `schoolOfficialGeneralAveragesModel.ts`, le client RPC `schoolOfficialGeneralAveragesApi.ts`, l'écran existant `LocalSchoolOfficialGeneralAverages.tsx`, ainsi que les trois petits raccordements au dashboard, à la navigation et au routeur. Les deux propositions SQL d'origine sont conservées pour revue ; elles ne sont **pas exécutées** sur le Supabase principal.

Le mode de démonstration fictive (`schoolnet_c3c4_demo`, données codées en dur et leurs branches d'exécution) a été **retiré de l'écran de livraison**. Les données de production seront uniquement celles que les comptes `school_admin` sont autorisés à lire via les services existants et, après GO SQL, les nouvelles RPC. Les données synthétiques restent exclusivement dans les tests automatisés.

## 2. Relevé réel du Supabase principal — lecture seule

Projet `anttmbhaphkhmkoqsofd`, PostgreSQL 17, statut `ACTIVE_HEALTHY`.

**Données agrégées du 30 novembre, sans information personnelle :**
- 14 profils, 2 écoles, 3 affiliations administratives d'école.
- 1 affectation élève/classe, 1 affectation enseignant/matière.
- 2 périodes, 1 coefficient matière/période, 1 coefficient d'évaluation.
- 1 lien de cours et 1 lien d'évaluation scolaires officiels.
- 10 remises d'évaluation, dont 6 au statut `published`; 15 évaluations au statut `published`.

Les tables du socle (écoles, affiliés, classes, liens officiels, périodes et notes) existent déjà et disposent de RLS. Les ENUM réels sont : `user_role` = `admin,teacher,student,parent,school_admin` ; `assessment_status` = `draft,published,closed` ; `submission_status` = `in_progress,submitted,graded,published`. La fonction `public.get_my_role()` existe.

**Absents à cette date du Supabase principal :** `schoolnet_private.school_official_curricula`, `schoolnet_private.school_official_curriculum_subjects`, `public.schoolnet_school_official_curriculum` et `public.schoolnet_school_official_general_averages`. La navigation seule ne suffit donc pas à prétendre que les moyennes générales sont activées.

Les fichiers SQL repris dans `supabase/proposals/` ne sont PAS des migrations applicables et doivent être confrontés aux dépendances et règles de sécurité existantes avant préparation d'une migration unique.

## 3. Comportement de l'interface consolidée

- Accès réservé au compte SCHOOLNET existant `school_admin`, avec **affiliation active à l'école**. Aucun compte, école ou élève fictif créé dans l'application.
- Les listes école / année / classe / période proviennent des services SCHOOLNET déjà livrés, selon les droits effectifs de la session.
- Le programme des matières attendues est explicitement approuvé par le responsable d'établissement. Les coefficients restent gérés dans le module déjà livré « Périodes et coefficients ».
- Les moyennes sont calculées uniquement par les RPC sécurisées à partir des évaluations **publiées**, jamais depuis des notes injectées par le navigateur.
- Un zéro publié est une note vraie ; une note absente reste manquante. Matière sans coefficient, évaluation manquante, transfert ambigu et période verrouillée sont traités sans inventer de résultat.
- **Tant que les RPC sont absentes, l'écran affiche « Activation SQL en attente »**, pas un jeu d'essai. Rien n'est publié et aucune fiche V1 n'est modifiée.

## 4. Preuves prévues et état des portes V8

| Étape | État | Preuve / condition de sortie |
|---|---|---|
| R1 : inventaire et sélection du code | **Réalisé sur GitHub** | Base main, provenance #40–48 et exclusions #49–73 explicites |
| R2 : compatibilité SQL, migration unique | **En préparation** | Vérification PostgreSQL/RLS/ENUM, test de restauration isolée, plan de rollback ; aucun SQL principal sans GO |
| R3 : calcul, zéro/NULL, coefficient, transfert | **Code réutilisé ; CI de consolidation à confirmer** | QA pure + réel Postgres/GoTrue sur données de test isolées |
| R4 : UI sans fiction raccordée à Auth | **Code consolidé ; recette Windows à confirmer** | Écoles/classes autorisées, états SQL absent/chargement/erreur/vide, desktop/mobile |
| R5 : lecture réelle et sécurité A/B | **À recetter après GO SQL** | Deux comptes existants autorisés ; refus inter-écoles sur base isolée |
| R6 : sauvegarde, SQL et postflight | **Non autorisé** | Preuve de restauration de copie isolée + GO SQL distinct |
| R7 : intégration main et Vercel | **Non autorisé** | PV métier, GO merge distinct et vérification de Vercel READY |

La CI de cette branche conserve un test de calcul pur, un test de navigation/contrats et une vraie recette `GoTrue JWT → PostgREST → PostgreSQL` avec deux écoles de test isolées. **Ces tests négatifs synthétiques ne remplacent pas la recette métier avec les utilisateurs SCHOOLNET.**

## 5. Commandes Windows ciblées APRÈS CI verte

Exécuter à partir du worktree de test propre :

```powershell
cd "D:\Bakary\10 autres\schoolnet-tests"
git status -sb
git fetch origin
git switch -c local/schoolnet-v8-s4c3c --track origin/feature/schoolnet-v8-s4c3c-release-candidate-20261130
git log -1 --oneline
npm run qa:v8-s4c3c
npm run qa:s4c3c2
npm run build
git restore -- tsconfig.app.tsbuildinfo
git status -sb
```

**Recette UI** : avec le vrai compte administrateur d'établissement déjà existant, ouvrir `http://localhost:5173/app/school/official-general-averages`. Avant activation SQL, l'état attendu est explicitement « Activation SQL en attente » ; ne pas engager les actions de programme tant que les RPC ne sont pas installées. Vérifier écoles, année, classe, période et état d'attente. Ne pas relancer les recettes des modules B.6 et antérieurs.

## 6. Verrous absolus

- Aucune installation SQL / migration / policy / compte dans le Supabase principal.
- Aucune fusion `main`, fermeture des PR historiques ou déploiement Vercel.
- Aucun remplacement de `public.report_cards`, des moyennes libres V1, ni mutation de notes `assessment_submissions`.
- L'activation réelle exigera une sauvegarde testée, une analyse des privilèges `SECURITY DEFINER` et des autorisations applicables, et **un GO distinct du propriétaire**.
- Les autres chantiers S4-D à M4 restent préservés, mais hors périmètre de cette unique livraison C.3-C.

**Décision en attente :** terminer CI et revue SQL, puis demander la validation de la branche de consolidation et, séparément, les autorisations de migration et de livraison.


## 7. Addendum du 30 novembre 2026 — installation réelle avec autorisation du propriétaire

**Ceci remplace les anciennes mentions « SQL non installé » contenues dans la fiche initiale ci-dessus.** Le propriétaire a explicitement autorisé de travailler directement sur le Supabase principal pour terminer S4-C.3-C après l'échec du diagnostic de restauration isolée sur `pg_cron`. Le diagnostic `pg_restore` dans l'image PostgreSQL générique avait échoué parce que l'extension `pg_cron` n'y était pas disponible ; **ce n'est pas une preuve d'invalidité de l'archive**. La restauration intégrale de l'archive privée reste **non prouvée**.

- **Migration SQL principale installée** : `20261130091246_schoolnet_v8_s4c3c_official_general_averages_20261130` (Supabase a confirmé `success:true`). Une seule migration atomique a ajouté les **deux tables privées** des catalogues de matières, les fonctions privées de calcul/autorisation et les **deux RPC publiques** officielles. Les deux scripts SQL historiques de #40–48 ont été repris sans modification des calculs.
- **Archive de migration synchronisée dans la PR #74** : `supabase/migrations/20261130091246_schoolnet_v8_s4c3c_official_general_averages_20261130.sql`. Le fichier recopie le SQL installé ; il ne doit **pas** être réexécuté ou poussé une seconde fois. L'enregistrement de cette migration **ne résout pas** la divergence historique précédente des migrations, qui reste un dossier distinct.
- **Postflight direct Supabase confirmé** : nouvelles tables et RPC présentes, RLS activée, `authenticated` peut exécuter les RPC, `anon` ne le peut pas et aucun accès direct aux deux tables privées n'est accordé à `anon` ou `authenticated`. Test de refus d'exécution des deux RPC avec `auth.uid()=NULL` : **PASS**. Le catalogue demeure **vide** (0 catalogue, 0 matière) jusqu'à une action explicite de l'administrateur d'établissement.
- **Non-régression des données principales vérifiée avant/après installation** : 14 profils, 2 établissements et 10 remises d'évaluation. Aucune remise, école, note, affiliation, donnée familiale ou bulletin V1 n'a été écrasé dans le périmètre de cette migration additive.
- Les avertissements de l'advisor « RLS enabled no policy » sur ces **deux nouvelles tables privées sans droit d'accès direct** sont cohérents avec l'architecture RPC contrôlée ; ils ne signifient pas un accès public. Les alertes de sécurité historiques restent suivies séparément.
- **État de la livraison** : SQL principal installé, mais **aucune approbation de matières, moyenne scolaire officielle calculée ou publiée, ni recette fonctionnelle utilisateur réelle n'est encore validée**. Le module ne sera marqué livré qu'après les tests de l'écran avec les comptes réels SCHOOLNET, la vérification de la sécurité inter-écoles, la décision de fusion dans `main` et l'accord de déploiement.
- **Verrous maintenus** : PR #74 brouillon ; aucune fusion `main`, aucun déploiement Vercel, aucune installation du circuit des bulletins S4-D et aucune restauration de données privées dans un environnement externe.

Prochaine action du workflow V8 : synchroniser la branche locale, lancer l'interface sur `http://localhost:5173/app/school/official-general-averages` avec le **vrai compte `school_admin` déjà affilié à son établissement**, puis observer et valider les contenus disponibles avant toute modification métier du programme scolaire.
