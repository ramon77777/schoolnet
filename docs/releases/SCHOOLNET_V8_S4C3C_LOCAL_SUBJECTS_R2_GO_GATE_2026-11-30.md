# SCHOOLNET V8 — S4-C.3-C / Porte R2 : sauvegarde réelle et restauration

**30 novembre 2026 — sous-lot matières académiques locales.**
**État : préflight lecture seule conforme ; restauration synthétique prouvée ; restauration de l'archive privée réelle en attente.**
La PR #74 reste en brouillon. Aucun SQL de matières locales appliqué au Supabase principal, aucune fusion `main`, aucun déploiement Vercel.

## 1. Preuve enregistrée

- Code testé : `supabase/proposals/s4c3c_v8_school_local_academic_subjects_CANDIDATE_ONLY.sql`.
- CI isolée : `.github/workflows/schoolnet-v8-c3c-local-restore-ci.yml`.
- Première base PostgreSQL 17.6 entièrement fictive : sauvegarde avant changement (archive personnalisée + SHA256), installation candidate, tests A/B et sauvegarde après.
- Deuxième base PostgreSQL 17.6 distincte : restauration de l'archive après avec vérification du RLS, des matières locales A/B, des associations de programme/coefficient/cours et de la révocation ; suppression **de la seule base de test** puis restauration de l'archive avant migration.
- **Résultat : CI réussie** — https://github.com/ramon77777/schoolnet/actions/runs/46410804718 .
- La preuve concerne les SQL candidats sur données synthétiques, **pas** le véritable `.dump` Windows de SCHOOLNET.

## 2. État réel du Supabase principal (lecture seule)

Preflight exécuté et conforme le 30/11/2026. Version PostgreSQL `170006` ; 1 matière globale ; 0 libellé/code invalide ; 0 doublon ; 8 clés étrangères pointant vers `academic_subjects` ; RLS actif ; ancienne contrainte code unique et politique de lecture d'origine présentes ; fonctions `is_admin()` et `is_school_admin_for(uuid)` disponibles ; 0 programme approuvé ; colonne `school_id` absente (ce qui est attendu avant migration).

L'extension **`pg_cron` est installée**. Cela explique qu'un dump brut puisse ne pas se restaurer dans le conteneur officiel PostgreSQL sans extension compatible.

Registre : **63 migrations côté Supabase / 55 fichiers Git**, 10 uniquement sur le serveur et 2 uniquement dans Git (`20261109140104`, `20261110090000`). Aucun `migration repair`, `db push` ou réécriture de l'historique ne doit être improvisé. Script d'audit autonome : `supabase/verification/s4c3c_local_subjects_preflight_readonly.sql`.

## 3. Action Windows privée requise — ne PAS envoyer de sauvegarde ni mot de passe

Les scripts existent déjà et ont une validation de syntaxe PowerShell 5.1 :
- `scripts/private-backups/Schoolnet-V8-Backup-Principal.ps1`
- `scripts/private-backups/Schoolnet-V8-Verify-Private-Restore.ps1`

Pré-requis sur le PC du propriétaire : PostgreSQL 17 côté `D:\Program Files\PostgreSQL\17\bin`, dossier `D:\SCHOOLNET_BACKUPS_PRIVES` et Docker Desktop local pour la restauration. Utiliser uniquement les paramètres **Host** et **User** affichés dans `Supabase > Connect`, en **Direct** ou **Session pooler** sur le port 5432. Le mot de passe est demandé localement par `pg_dump` sans être envoyé à l'assistant.

Dans PowerShell VS Code, après arrêt éventuel du serveur Vite :
```powershell
cd "D:\Bakary\10 autres\schoolnet-tests"
git status -sb
git pull --ff-only
& ".\scripts\private-backups\Schoolnet-V8-Backup-Principal.ps1"
```
Un `tsconfig.app.tsbuildinfo` modifié par le build peut être rétabli avec `git restore -- tsconfig.app.tsbuildinfo` **uniquement s'il est le seul fichier modifié et n'abrite pas un travail à conserver**. L'archive n'est jamais ajoutée au dépôt. Résultat attendu du dump : `BACKUP_CREATED_AND_CATALOGUE_READABLE`, avec `RESTORE_NOT_YET_VALIDATED`. Ce message n'est pas la preuve d'une restauration.

Puis sur **la même machine**, Docker Desktop configuré en `desktop-linux` local :
```powershell
& ".\scripts\private-backups\Schoolnet-V8-Verify-Private-Restore.ps1"
```
Résultat idéal : `ISOLATED_POSTGRESQL_RESTORE_AND_CORE_COUNTS_OK` suivi de `ISOLATED_DOCKER_CONTAINER_REMOVED`. En cas de `RESTORE_NOT_VALIDATED` ou d'erreur mentionnant des rôles/extensions/`pg_cron`, **ne pas supprimer l'archive** : cela signifie que la cible doit être rendue compatible Supabase, pas que le dump est nécessairement invalide. Le diagnostic privé reste dans `D:\SCHOOLNET_BACKUPS_PRIVES` et ne doit pas être transmis sans nettoyage rigoureux.

**Retour attendu dans le chat :** seulement les libellés d'état ci-dessus et les indicateurs booléens `ContainsProfiles`, `ContainsSchools`, `ContainsAuthUsers`, `ContainsSchoolnetPrivateSchema`. Ne transmettre ni `.dump`, ni chaîne de connexion, ni journal complet, ni mot de passe, ni noms/e-mails.

## 4. Barrières de décision

- [x] UI locale du responsable d'établissement + recette Windows (17 tests / build) validés.
- [x] PostgreSQL A/B : refus inter-établissements, permissions et révocation.
- [x] Sauvegarde/restauration/retour arrière du SQL **synthétique** validée sur deux bases jetables.
- [x] Préflight métadonnées du Supabase réel, lecture seule.
- [ ] **Archive récente du vrai Supabase principal**, inventaire et SHA256.
- [ ] **Restauration suffisante de cette archive sur cible privée indépendante**, avec comptages de cohérence, rôles/extensions pris en compte.
- [ ] Plan d'incident et choix de réconciliation non destructif des migrations divergentes.
- [ ] **GO SQL de production distinct** ; ensuite recette réelle et GO `main`/Vercel séparés.

**Ne jamais exécuter `dropdb`, `pg_restore`, le script CI ni une migration SQL contre le Supabase principal.** Les scripts de restauration cités ne peuvent modifier que la cible isolée locale. Une archive de DB ne contient pas automatiquement les octets Storage ni la configuration complète GoTrue.
