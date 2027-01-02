# SCHOOLNET V9 — Gel final du calendrier et reprise isolée
**Date : 2 janvier 2027 — qualification de la branche candidate uniquement.**

## Constat sur le projet réel, vérifié avant et après
- 2025-2026 inactive ; **2026-2027 active** ; 2027-2028 inactive. Aucun chevauchement de dates ni double année active.
- La RPC historique `public.admin_set_current_school_year(uuid)` est SECURITY DEFINER, avec EXECUTE authenticated et service_role. Définition revue : MD5 `4f06ec2ae27a5bae5db27ad7efcb8913`.
- Les ACL et la politique RLS `school_years_admin_all` permettent les écritures directes aux administrateurs. L'ancien écran faisait l'activation directe et la suppression, et activait implicitement la première année créée.
- Contrôle complet en lecture seule strictement identique après publication : empreintes inscriptions, événements, années, classes, liens de registre, affectations, autorité S4-E1, état et ACL R2.5. Le périmètre R2.5 déjà actif du pilote reste intact. Le candidat annuel n'est pas présent dans la base réelle.
- Main et Vercel production READY inchangés au commit `72172c59921f904808460a4cb62aec3fdf639d2e`. Aucune fusion, migration, activation, création ou correction de dossier réel.

## Livraison candidate
Branche existante `feature/schoolnet-v9-lot5d-ext-b-20270101`, commit exact `c2636f39f3a3e5b26f44a6859633ace9c0cfc49f`.
Paquet revu hors des migrations : `release-candidates/lot5d-annual-decisions/calendar/`.
L'écran existant AdminSchoolYears conserve lecture et création inactive ; lien vers le passage annuel existant. DDL séparé à autoriser ultérieurement : ancienne RPC neutralisée et droits retirés, garde ALWAYS sur l'identité/libellé/dates/activation/suppression/TRUNCATE, exclusion GiST des périodes qui se chevauchent. Les ACL et RLS de table, les triggers existants et les autres fonctions restent inchangés. Le propriétaire peut toujours modifier le DDL : le gel protège les voies d'écriture, non une altération volontaire du schéma par un administrateur SQL privilégié.
Choix de sécurité : les corrections de libellé/période et la suppression même d'une année inactive sont gelées jusqu'à procédure spécifique. updated_at reste technique. Une future activation officielle du moteur annuel nécessitera d'adapter le gel de façon transactionnelle, avec approbation séparée.

## Preuves de recette
- Tests Node ciblés et non-régression : 1 257/1 257. ESLint : 0 erreur, 12 avertissements existants ; build TypeScript/Vite réussi, avertissement de taille de bundle.
- GitHub Actions : 6/6 jobs réussis (contrats, historique, reprise, Auth/Storage, navigateur/volume, installation dormante et calendrier).
- [Recette GitHub Actions](https://github.com/ramon77777/schoolnet/actions/runs/53248777317) — [job spécifique](https://github.com/ramon77777/schoolnet/actions/runs/53248777317/job/164900948123).
- Paquet dormant préexistant : 9/9 marqueurs; gel calendrier : 8/8 marqueurs distincts.
  1. Installation sans revue et signature périmée refusées, empreintes intactes.
  2. Données fictives, RLS, catalogue hors delta prévu et sentinelle R2.5 préservés.
  3. Installation répétée refusée et aucune altération.
  4. Lecture et création inactive autorisées au bon rôle ; activation, modification, suppression, TRUNCATE et chevauchement refusés ; contrôles admin, apprenant, service_role et propriétaire/replica.
  5. Empreintes complètes inchangées à l'issue des essais.
  6. Archive PostgreSQL 17 avant installation restaurée et comparée sur une base distincte.
  7. Archive après installation restaurée et comparée sur une autre base ; rejeu des refus et comparaison des empreintes.
  8. Clones supprimés ; base principale de recette également détruite.
- Chaque restauration porte exclusivement sur des données artificielles. Les scripts ne sont pas destinés à restaurer le projet hébergé.

## Exploitation et sauvegarde
Réutiliser l'existant avant toute installation réelle :
- `scripts/private-backups/Schoolnet-V8-Backup-Principal.ps1` : sauvegarde privée de PostgreSQL avec manifeste SHA-256, PC utilisateur uniquement et contrôle d'identité du projet.
- `scripts/private-backups/Schoolnet-V8-Backup-Storage.ps1` et `Schoolnet-V8-Backup-Storage.mjs` : export privé des objets et manifeste. Les sauvegardes DB du fournisseur n'incluent pas les octets Storage.
- `scripts/private-backups/Schoolnet-V8-Verify-Private-Restore.ps1` et `Schoolnet-V8-Diagnose-Restore-Local.ps1` : restauration/diagnostic privé sur Docker local, jamais CI pour les archives réelles.
- `scripts/private-backups/Schoolnet-R25-G3-Export-Compatible.ps1` : vérifier la compatibilité des archives et éléments R2.5 selon la procédure existante.
Leur portée V9 et les extensions gérées doivent être revérifiées avant usage. Aucun de ces scripts réels n'a été exécuté ici ; ni disponibilité/récence d'une archive réelle ni récupération hébergée Auth/Storage n'ont été vérifiées. Voir le README du paquet pour le runbook, notamment sauvegarde séparée des fichiers, contrôles et retour ciblé sans écrasement de données.

## Décision
GO technique du candidat calendrier ; **NO-GO de mise en production** tant que la sauvegarde réelle privée, le RPO/RTO, la revue de déploiement et le GO explicite ne sont pas acquis. L'ancienne RPC est encore accessible dans l'environnement réel ; le correctif publié sur la branche ne l'a pas modifiée.
