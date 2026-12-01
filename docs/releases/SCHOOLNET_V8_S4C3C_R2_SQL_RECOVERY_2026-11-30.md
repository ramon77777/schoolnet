# SCHOOLNET V2 — WORKFLOW V8 / R2 S4-C.3-C
## Preflight SQL, sauvegarde/rétablissement indépendant et verrou de production

**30 novembre 2026 — PR #74 en brouillon. Aucun SQL exécuté sur le Supabase principal.**

### 1. Réutilisation de l'existant, pas de nouveau module fictif

La PR #74 reste fondée directement sur le `main` livré (`e2824230`). Les SQL déjà développés dans les PR #40–48 sont repris sans renommer ni réécrire les deux propositions :

1. `supabase/proposals/s4c3c3_official_curriculum_and_general_average_kernel.sql` — catalogue privé et calcul SQL sécurisé ;
2. `supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql` — authentification, droits d'établissement, programmes et moyennes.

L'écran de livraison S4-C.3-C ne comporte plus de mode `schoolnet_c3c4_demo` et n'affiche pas de note fictive. Les éventuelles données de test de cette phase se trouvent **exclusivement dans les tests CI isolés**, jamais dans les comptes SCHOOLNET.

### 2. Preflight réel Supabase — métadonnées uniquement (lecture seule)

Projet Supabase principal `anttmbhaphkhmkoqsofd`, PostgreSQL 17, sain lors de l'observation. Les **16 tables** dépendantes existantes ont été vérifiées dans `pg_catalog` (noms, colonnes, RLS), ainsi que `public.get_my_role()`, l'accès `authenticated` au schéma `schoolnet_private`, et les ENUM réellement installés :

- `user_role` : admin, teacher, student, parent, school_admin ;
- `assessment_status` : draft, published, closed ;
- `submission_status` : in_progress, submitted, graded, published.

**Absents et donc non installés** : `schoolnet_private.school_official_curricula`, `schoolnet_private.school_official_curriculum_subjects`, `public.schoolnet_school_official_curriculum`, `public.schoolnet_school_official_general_averages`. Les tables scolaires et leurs autorisations anciennes n'ont pas été modifiées.

**Important : l'historique reste divergent** : 62 versions de migrations dans la base, 54 fichiers Git, 10 versions présentes uniquement dans le registre distant et 2 uniquement dans Git. Ce constat est documenté et n'autorise **aucun `migration repair` ou `db push` improvisé**. La présence d'un objet ne prouve pas l'identité historique du SQL qui l'a créé. Une migration unique n'est **pas encore créée ni applicable**.

### 3. Nouvel essai de sauvegarde/rétablissement qui teste LE VRAI SQL C.3-C, pas seulement un schéma « mock »

Le sous-lot historique C.3-C.3.5.3.7 avait déjà prouvé la sauvegarde/restauration de tables et RLS fictives sans installer les RPC scolaires. **Il n'est pas répété.** Le nouveau test `tests/v8-s4c3c-r2/run-sql-backup-restore.sh` se concentre strictement sur les deux propositions SQL de la livraison actuelle :

1. Démarre **deux serveurs PostgreSQL 17.6 indépendants** dans les seuls services éphémères de GitHub Actions : source locale `127.0.0.1:55432` et cible locale `127.0.0.1:55433`.
2. Installe la structure scolaire de recette C.3-C **déjà validée**, avec un faux `auth.uid()` *uniquement dans les conteneurs*, sans Supabase hébergé et sans vrais comptes.
3. Charge des données minimales **synthétiques** : écoles A/B, administrateurs A/B, une matière, deux élèves A (note 0 publiée vs absence de note), un élève B.
4. Sauvegarde la source **avant SQL C.3-C**, au format PostgreSQL personnalisé via `pg_dump -Fc`, avec empreinte SHA-256.
5. Exécute les **deux fichiers SQL C.3-C existants en une seule transaction PostgreSQL** sur la source jetable (avec `psql -1`, arrêt si erreur), puis valide le catalogue, la note zéro, la note manquante, le refus inter-école, les droits d'exécution et RLS.
6. Sauvegarde l'état **après SQL**, vérifie empreinte et inventaire du fichier, puis restaure le tout via `pg_restore --single-transaction --exit-on-error` sur l'autre serveur PostgreSQL.
7. Vérifie sur la cible la présence des **vraies nouvelles tables/RPC**, l'approbation de programme, le refus d'accès à B depuis A, les données existantes et l'intégrité des notes.
8. Sur la **cible de test seulement**, détruit sa base et restaure la sauvegarde **d'avant la migration** ; vérifie que les nouvelles tables/RPC sont absentes et que les données/RLS d'origine sont intactes.
9. Détruit conteneurs et archives éphémères. Aucun fichier dump ni secret n'est joint aux artefacts GitHub.

La recette de permissions inter-école avec **véritables JWT GoTrue/PostgREST** reste couverte séparément par les **15 tests réussis de CI #46376862396**. Le faux `auth.uid()` utilisé pour le test de restaurabilité n'est pas une authentification réelle et ne doit jamais être pris pour tel.

### 4. Limites de preuve : CE QUI N'EST PAS RESTAURÉ

Le nouveau test atteste uniquement le comportement des **fichiers SQL C.3-C proposés** et la restaurabilité des archives **synthétiques PostgreSQL**. Il ne démontre **pas** la restauration du véritable fichier `D:\SCHOOLNET_BACKUPS_PRIVES\*.dump`, de vrais comptes Auth, des sessions GoTrue ni des octets Storage. Un dump de base de données ne contient pas automatiquement les octets des objets Storage. **Aucune restauration réelle n'a été autorisée ou effectuée.**

Les anciennes archives vues sur Windows comportaient plusieurs fichiers de **0 Ko**, inutilisables en tant que preuve de sauvegarde ; les fichiers non vides **ne sont pas considérés restaurables avant test**.

### 5. Rollback de production : PAS la commande de test

Le `dropdb` du script CI détruit **uniquement la base jetable identifiée sur le port 55433**, dans un runner GitHub isolé. **Interdiction absolue de l'exécuter sur Supabase principal, sur PostgreSQL local déjà utilisé par d'autres projets, ou sur une sauvegarde privée réelle.**

Un futur retour arrière en production exigerait un plan d'incident validé, une sauvegarde intégrale récente effectivement restaurable sur une cible séparée, une fenêtre d'interruption/écriture, et une décision explicite. Une restauration à un point antérieur peut perdre les écritures effectuées après sauvegarde. Ne jamais effacer les catalogues de matières s'ils contiennent déjà des données réelles.

### 6. Portes encore fermées

| Porte V8 | État | Nécessaire avant déblocage |
|---|---|---|
| R1 Consolidation depuis `main` | Réalisée, CI 49/49 (34 code + 15 Auth) | Recette Windows non clôturée |
| R2 Compatibilité en lecture seule | Contrôlée pour les dépendances ciblées | Vérification continue sur la dernière structure |
| R2 SQL C.3-C + sauvegarde synthétique indépendante | **En cours de recette CI** | CI R2 verte |
| R2 Historique migrations 62/54 | **Bloqué** | Décision de réconciliation non destructive, sans réparation aveugle |
| R2 Vraie sauvegarde DB/Auth/Storage et restauration privée | **Non autorisée / non prouvée** | Cible indépendante et GO explicites dédiés |
| R3/R4 Moyennes sur comptes réels | Code prêt / SQL absent de la base principale | GO SQL, recette réelle établissement |
| R5/R6/R7 Fusion et Vercel | **Bloquées** | PV de recette et autorisations distinctes |

**Aucun accès à la sauvegarde réelle, aucune restauration réelle, aucun SQL Supabase principal, aucune fusion `main`, aucun déploiement Vercel et aucun réexamen des lots déjà clôturés.**

### 7. Références techniques

- [PostgreSQL 17 — pg_restore](https://www.postgresql.org/docs/17/app-pgrestore.html), restauration d'une archive créée par `pg_dump` et avertissement sur la confiance accordée aux scripts contenus dans les archives ;
- [Supabase — Database Backups](https://supabase.com/docs/guides/platform/backups) ;
- [Supabase — Database Functions](https://supabase.com/docs/guides/database/functions) ;
- Historique interne : `docs/releases/SCHOOLNET_S4C3C3533_MIGRATIONS_BACKUP_RESTORE.md` et `docs/releases/SCHOOLNET_S4C3C3538_ISOLATED_RESTORE_TARGET_PREPARATION_2026-11-26.md` (conservés dans leurs PR historiques, non fusionnées dans `main`).
