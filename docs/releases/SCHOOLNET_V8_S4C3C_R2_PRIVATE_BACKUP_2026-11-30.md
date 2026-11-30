# SCHOOLNET V8 — R2 / Sauvegarde privée actualisée et restauration locale

**30 novembre 2026 — PR #74 en brouillon ; aucun SQL appliqué au Supabase principal.**

## Décision et limites

Le propriétaire de SCHOOLNET a **autorisé** une nouvelle sauvegarde de l'état actuel de Supabase et la **préparation/vérification de sa restauration dans une cible isolée**, mais **pas** l'application des deux SQL S4-C.3-C, une fusion main ni un déploiement.

L'assistant a accès aux métadonnées Supabase et au dépôt GitHub mais **pas** au disque local Windows ni aux identifiants PostgreSQL privés. Les scripts sont stockés sur la PR uniquement comme **code sans secrets**, et sont à **exécuter par le propriétaire sur son PC**. Ils ne font **aucune** sauvegarde distante automatiquement.

- Sauvegardes historiques du 17/11 et 24/11 : 3 archives non vides avec catalogue lisible, 4 fichiers de 0 Ko inutilisables ; pas de restauration prouvée. La dernière archive précède main du 25/11.
- Les contrôles CI R2 sur deux PostgreSQL 17.6 synthétiques sont déjà validés et **ne doivent pas être répétés**.
- Aucune archive, aucun mot de passe ni journal confidentiel ne doit être transféré vers GitHub, ChatGPT ou Vercel.

## A. Nouvelle sauvegarde du Supabase principal (lecture seule)

**Fichier GitHub :** scripts/private-backups/Schoolnet-V8-Backup-Principal.ps1

Dans Supabase Studio, projet principal SCHOOLNET :
1. Ouvrir **Connect** et choisir **Direct connection** (port 5432) si le réseau permet IPv6 ; sinon **Session pooler** (port 5432), **jamais Transaction pooler** (6543).
2. Relever **uniquement** Host et User. **Ne jamais copier-coller la connexion entière ou le mot de passe dans le chat, le dépôt ou une commande PowerShell**.
3. Dans PowerShell 5.1, worktree de test synchronisé sur PR #74 :

    cd "D:\Bakary\10 autres\schoolnet-tests"
    git pull --ff-only
    & ".\scripts\private-backups\Schoolnet-V8-Backup-Principal.ps1"

4. Le script valide que Host/User correspondent à la référence du projet \`anttmbhaphkhmkoqsofd\`, n'accepte que le port 5432, demande le mot de passe via la **saisie masquée de pg_dump --password**, puis crée une archive \`pg_dump -Fc --no-owner\` dans \`D:\SCHOOLNET_BACKUPS_PRIVES\`. Les ACL sont conservées dans l'archive ; le mot de passe n'est jamais enregistré dans le dépôt.
5. Il contrôle la taille, le catalogue \`pg_restore --list\`, les tables public.profiles et public.schoolnet_schools, puis écrit un fichier d'empreinte \`SHA256\`. Les anciens dumps ne sont jamais écrasés.
6. Le message attendu est **BACKUP_CREATED_AND_CATALOGUE_READABLE** et non pas "restauration prouvée". Les messages \`ContainsAuthUsers\` et \`ContainsSchoolnetPrivateSchema\` qualifient le contenu de l'archive.

**Si le dump échoue (IPv6, session pooler, permissions, réseau)** : arrêter et diagnostiquer la sortie SANS coller de mots de passe. Ne pas réessayer par \`db push\` ou une manipulation Supabase principal.

## B. Essai de restauration séparé, sur l'ordinateur

**Fichier GitHub :** scripts/private-backups/Schoolnet-V8-Verify-Private-Restore.ps1

Dans PowerShell 5.1, Docker Desktop doit afficher Engine running et son contexte local doit être \`desktop-linux\`.

    cd "D:\Bakary\10 autres\schoolnet-tests"
    & ".\scripts\private-backups\Schoolnet-V8-Verify-Private-Restore.ps1"

Le script retrouve la dernière archive V8 non vide et vérifie l'empreinte SHA-256 avant toute opération. Il refuse un contexte Docker distant, un hôte distant, une archive hors \`D:\SCHOOLNET_BACKUPS_PRIVES\`, un nom inattendu et une empreinte incorrecte.

Il crée un **nouveau** conteneur temporaire officiel \`supabase/postgres:17.6.1.136\` avec \`--network none\`, **aucun port publié, aucun volume attaché**. La copie de l'archive reste sur la machine ; le conteneur est supprimé dans \`finally\`. Il vérifie une seconde fois l'empreinte dans le conteneur puis tente un \`pg_restore --single-transaction --exit-on-error --no-owner --no-acl\` sur cette base exclusivement. Les statistiques affichées sont des **comptages agrégés** de profils, établissements, affectations et remises, jamais des identités.

**Correction du 30/11/2026 :** la première tentative avec l'image PostgreSQL générique a échoué car `pg_cron` était absent. L'archive privée, déjà vérifiée par SHA256, n'a pas été modifiée. Le script utilise maintenant l'image officielle `supabase/postgres:17.6.1.136` dont le support `pg_cron` a été vérifié dans une CI Docker isolée. Le script valide la présence de l'extension avant toute copie de l'archive et conserve un diagnostic privé en cas d'autre erreur. Cela n'implique **PAS** une restauration intégrale réussie des services gérés Auth/Storage.

**Point de vérité :** l'archive brute de Supabase peut dépendre de rôles, extensions ou schémas gérés qui **n'existent pas** dans le conteneur PostgreSQL standard. En cas d'échec, le message **RESTORE_NOT_VALIDATED** est attendu et n'implique pas que l'archive soit corrompue. Les diagnostics restent dans un fichier local privé \`SCHOOLNET_V8_RESTORE_DIAGNOSTIC_*.log\`; ils ne doivent pas être envoyés en entier. Nous choisirons alors une restauration compatible Supabase, sans répéter inutilement tous les tests.

Même si le test PostgreSQL réussit, il ne démontre ni le redémarrage de GoTrue/Auth, ni la validité des sessions, ni les octets Storage. Le fichier \`.dump\` comprend éventuellement la table \`auth.users\` mais pas tous les paramètres du service Auth ni les fichiers stockés dans des buckets Storage.

## C. Conditions d'acceptation V8

- [ ] Nouvelle archive de la base courante créée **après** le 25/11/2026, non vide, avec SHA256.
- [ ] Catalogue public, private et Auth répertorié ; exclusions explicitées.
- [ ] Vérification sur une cible de restauration **indépendante** et résultat enregistré, y compris les restrictions de rôles Supabase.
- [ ] Aucune fuite d'identifiants, d'archives ou de journaux confidentiels.
- [ ] Comparaison des comptages métier avec le cliché de référence, sans exposer de données personnelles.
- [ ] Revue de l'écart des migrations hébergées/Git **62/54**, sans réparation automatique.
- [ ] Autorisation **SQL principal distincte**, uniquement après restauration jugée suffisante.
- [ ] Recette avec **les utilisateurs existants**, puis GO de fusion main et Vercel distincts.

Les conditions non cochées **interdisent** de déclarer S4-C.3-C livré.

## Source externe et avertissement

Supabase recommande ses exports CLI pour reconstituer un projet, car une sauvegarde \`pg_dump\` brute comprend des objets gérés et peut poser des difficultés lors d'une restauration. Le test dans un conteneur PostgreSQL standard constitue un **diagnostic** utile, pas une preuve de migration totale vers Supabase. Supabase rappelle également que les backups DB stockent les métadonnées Storage, mais **pas** les octets des fichiers : https://supabase.com/docs/guides/platform/backups et https://supabase.com/docs/guides/self-hosting/restore-from-platform .


## D. Diagnostic privé du second échec — classification locale uniquement

Le 30/11/2026, l'image Supabase compatible a confirmé `SUPABASE_PG_CRON_EXTENSION_AVAILABLE`, mais l'archive réelle a encore provoqué `RESTORE_NOT_VALIDATED` (code 1). **La cause exacte n'apparaît pas sur la console.** Aucun nouveau dump ne doit être créé pour ce diagnostic et le journal privé ne doit pas être diffusé.

Script ajouté : `scripts/private-backups/Schoolnet-V8-Diagnose-Restore-Local.ps1`. Il lit en local la dernière trace `SCHOOLNET_V8_RESTORE_DIAGNOSTIC_*.log`, ne révèle **ni texte SQL ni noms d'utilisateurs/objets**, et retourne une catégorie stable : `ROLE_MISSING`, `EXTENSION_MISSING`, `OBJECT_ALREADY_PRESENT`, `PRIVILEGE_MISSING`, `SCHEMA_MISSING`, `PRELOAD_REQUIRED`, etc. ou `OTHER_SQL_ERROR`. Il n'exécute aucune opération Docker, PostgreSQL ou réseau.

```powershell
cd "D:\Bakary\10 autres\schoolnet-tests"
git pull --ff-only
& ".\scripts\private-backups\Schoolnet-V8-Diagnose-Restore-Local.ps1"
```

Ne partager que `PRIVATE_RESTORE_DIAG=...` et les indicateurs d'état, **jamais le journal `.log`, l'archive `.dump`, le SQL d'erreur brut ou une capture contenant ces éléments**. La restauration réelle demeure non validée jusqu'à un nouvel essai sur cible compatible, puis contrôles d'intégrité indépendants.

## E. Collision d'objet déjà présent — second diagnostic sans fuite

Le diagnostic privé du 30/11/2026 a fourni `PRIVATE_RESTORE_DIAG=OBJECT_ALREADY_PRESENT` (une ligne d'erreur). Ce résultat ne prouve **ni que les données SCHOOLNET sont dupliquées, ni que le dump est corrompu**. Un `pg_dump` brut de Supabase inclut des objets internes pouvant préexister sur l'image officielle.

La classification locale affiche désormais `PRIVATE_RESTORE_OBJECT_KIND` et `PRIVATE_RESTORE_OBJECT_SCOPE` à partir d'une liste fermée. Elle ne révèle aucun nom non autorisé, aucune requête SQL et n'ouvre aucune connexion. Réutiliser uniquement `Schoolnet-V8-Diagnose-Restore-Local.ps1`, **sans relancer `pg_restore`** pour cette étape.

**Stratégie de correction :** ne pas utiliser aveuglément `--clean`, `--if-exists` ou `--disable-triggers` sur le dump brut, même dans un conteneur temporaire, et ne pas assimiler une restauration partielle à un succès. Supabase recommande d'utiliser la CLI `supabase db dump` avec export séparé des rôles, du schéma et des données. Cette voie applique les exclusions spécifiques aux objets internes que `pg_dump` brut ne traite pas. Préparer, en parallèle de l'archive brute déjà conservée, une exportation privée compatible avec restauration autonome et contrôles réels de tables, RLS et clés étrangères ; ne pas demander de secrets dans le chat.

Source officielle : https://supabase.com/docs/guides/self-hosting/restore-from-platform

L'activation SQL S4-C.3-C reste interdite tant que les sauvegardes et une procédure de reprise pertinente ne sont pas vérifiées. Aucun lancement automatique de CLI, aucun changement au Supabase principal.
