# SCHOOLNET V9 — Audit de disponibilité des sauvegardes
**2 janvier 2027 — audit en lecture seule ; aucune sauvegarde hébergée déclenchée.**

## État réel du fournisseur et sauvegardes privées

- Projet principal `schoolnet_2.0` actif et sain, PostgreSQL 17.6, région eu-west-1, **plan Free**. Page Supabase Database > Backups > Scheduled : « Free Plan does not include project backups. » Aucun point de sauvegarde géré accessible sur ce plan. PITR non inclus ; ne pas déduire son activation de archive_mode=on. Aucun abonnement ni service supplémentaire souscrit.
- Taille DB PostgreSQL mesurée : 106 908 819 octets (102 Mio environ), 17 comptes Auth, 3 inscriptions. 74 tables public, 104 schoolnet_private, 27 auth, 10 storage. Le volume physique n'est pas la taille d'un dump.
- Dernière archive privée **documentée** : 8 décembre 2026, archive PostgreSQL brute lisible (catalogue + hash) selon le rapport V8 du 08/12 et G.3 du 15/12. Son fichier, sa présence, sa fraîcheur et son hash ne sont pas revérifiables à distance dans cet audit ; aucune restauration opérationnelle complète de l'archive prouvée. Historique du diagnostic sur objets gérés : BUILTIN_SCHEMA / OBJECT_ALREADY_PRESENT. Ne pas relancer en aveugle le pg_restore brut. L'extension http (1.6) est désormais présente en plus des extensions historiques ; prévoir la compatibilité et la neutralisation des appels externes dans la cible de restauration.
- Préflight export compatible : les deux tables vectorielles exclues sont toujours vides ; 1 trigger personnalisé sur auth.users. En revanche, 3 entrées Vault (ancien relevé : zéro) et 2 jobs cron actifs existent désormais. Aucun nom, contenu ni secret n'a été lu. La reconstitution des paramètres/secrets sur la cible indépendante est une étape séparée : nouveaux secrets locaux, aucun secret hébergé communiqué, et jobs neutralisés avant toute restauration. Ne pas supposer ces paramètres couverts par les dumps.
- Les sauvegardes DB du fournisseur n'incluent pas les octets Storage. Voir https://supabase.com/docs/guides/platform/backups. Free requiert une stratégie d'export privé régulier. La page du projet est accessible dans Database > Backups : https://supabase.com/dashboard/project/anttmbhaphkhmkoqsofd/database/backups/scheduled.

## Inventaire Storage réel (métadonnées agrégées)

| Bucket | Public | Objets | Octets déclarés |
|---|---:|---:|---:|
| assessment-instructions | Non | 13 | 3 884 044 |
| course-resources | Non | 3 | 73 992 757 |
| homework-submissions | Non | 4 | 6 344 380 |
| platform-assets | Oui | 1 | 1 145 790 |
| public-library | Oui | 2 | 1 108 221 |
| schoolnet-incident-evidence | Non | 1 | 0 |
| schoolnet-profile-avatars | Non | 1 | 1 145 790 |
| schoolnet-v2-pilot-private-pdf | Non | 3 | 67 099 |
| student-enrollment-documents | Non | 0 | 0 |
| **Total** | **7 privés / 2 publics** | **28** | **87 688 081** |

RLS Storage actif, 28 politiques, aucun objet sans bucket, aucune taille inconnue. L'unique objet de zéro octet est un marqueur de dossier `.emptyFolderPlaceholder`, confirmé par comptage agrégé sans lire son chemin. Le nouvel espace incident et le marqueur expliquent la différence de +1 bucket et +1 objet par rapport au relevé V8 du 08/12, sans augmentation des octets. Ce relevé ne prouve ni la lisibilité effective des objets ni l'existence de leur copie hors site.

## Adaptation de l'existant, candidate uniquement

Réutiliser les deux scripts Storage de V8. Le mode historique par défaut demeure strict : 8/27/87 688 081, 3 PDF. Le nouveau mode explicite `-V9Reviewed20270102` attend le relevé révisé 9/28, même nombre d'octets, chaque bucket selon ses droits/compteurs, zéro octet uniquement pour le marqueur attendu, les 3 PDF pilotes et double inventaire avant/après. Il est refusé dès dérive ; effectuer un nouvel audit plutôt que modifier aveuglément les nombres. Windows local seulement, CI interdite ; saisie masquée locale, ancienne clé service_role strictement liée au projet, transport Storage exclusivement en consultation, aucun nouveau secret. Le mode V9 produit un nouveau dossier privé et revalide hors ligne les chemins physiques SHA-256, l'empreinte du manifeste, la totalité des octets, compteurs et contenu PDF, sans utiliser de réseau durant cette vérification. Les tests sont fictifs, aucun téléchargement réel.

## Tests locaux
24/24 contrôles ciblés (y compris contrats V8/G.3, marqueur, rejet de dérive et altération du fichier/manifest) ; 1 262/1 262 tests de non-régression locaux ; ESLint ciblé sans erreur. CI G.3 existante et élargie à la même branche candidate : 1/1 job réussi, 24/24 tests, parse PowerShell 5.1 G.3 et Storage V9 réussi (sans exécution réelle). [Preuve GitHub Actions](https://github.com/ramon77777/schoolnet/actions/runs/53270803732).

Commit de qualification : `718584e693959cafaf7c8c3de4039f9e69b47196`. Après audit : 3 inscriptions, 5 événements, 3 liens de registre de classe, 1 affectation, 9 buckets et 28 objets ; année active 2026-2027. Main et Vercel production READY restent au commit `72172c59921f904808460a4cb62aec3fdf639d2e`.

## Plan opérationnel proposé pour Free (à approuver)

1. Vérification sur PC privé : utiliser D:\SCHOOLNET_BACKUPS_PRIVES hors Git, contrôler accès/chiffrement, espace, manifestes, dates ; ne communiquer au support que les statuts agrégés. Le poste propriétaire n'est pas disponible à distance.
2. Réutiliser `Schoolnet-R25-G3-Export-Compatible.ps1` (préflight sans secret par défaut ; export explicite seulement) pour rôles, schéma, données, et `Schoolnet-V8-Backup-Principal.ps1` pour l'archive brute complémentaire. Fenêtre calme, SQL cohérent, inventaires avant/après, manifestes SHA-256, nouvelle destination sans écraser les anciennes. Compte tenu des exclusions CLI, vérifier séparément objets personnalisés des schémas Auth/Storage, configuration, extensions, jobs et métadonnées. Ne pas copier les secrets dans Git, chat, CI ou journaux.
3. Au même point de sauvegarde, après revue fraîche de l'inventaire, utiliser sur Windows `scripts/private-backups/Schoolnet-V8-Backup-Storage.ps1 -V9Reviewed20270102`. Attendre les statuts 28/28, 87 688 081 octets, 3/3 PDF et V9 offline hashes. Ne pas considérer une copie partielle, un marqueur manquant dans l'API ou une divergence comme une réussite. Le code supporte explicitement le marqueur zéro octet ; accès API réel à confirmer. Aucune exécution réelle effectuée ici.
4. Conserver la sauvegarde DB et le manifeste Storage avec la même date de capture, sur un support privé chiffré et une seconde copie distincte chiffrée. Proposition : captures quotidiennes jusqu'à preuve d'un RPO de 24 h ; capture supplémentaire avant chaque livraison significative. Viser une restauration en 4 h, objectif seulement, pas un délai mesuré. Vérifier régulièrement les deux copies et mesurer les temps. Une rétention de 7 captures quotidiennes et 4 hebdomadaires est une proposition ; elle devra être validée en fonction de l'espace et des règles de conservation, sans suppression automatique des archives actuelles.
5. Utiliser un environnement indépendant compatible Supabase/Postgres 17 ; isoler réseau, courriels, paiements, jobs cron, HTTP/webhooks, workers et identifiants ; restaurer données/ACL/Auth et octets via l'API Storage. Comparer les inventaires et hash, tester accès par rôle. Aucune restauration sur principal ; ne pas considérer l'essai SQL fictif réussi du 02/01 comme une preuve de récupération intégrale des vraies archives.
6. GO production subordonné aux preuves réelles de disponibilité, intégrité et restauration. Sans PC ou destination privée autorisée, ne pas extraire les lignes/archives vers l'espace partagé. De préférence le propriétaire conserve lui-même les clés et archives. Le projet peut poursuivre les travaux de préparation sur données fictives.

Références : rapports V8 `SCHOOLNET_V8_CONSOLIDATION_2026-12-08.md`, `SCHOOLNET_V8_R25G3_PRIVATE_BACKUP_PREPARATION_2026-12-15.md`; recette PostgreSQL calendrier précédente, GitHub Actions 53248777317 (8/8 contrôles fictifs). Aucun changement des inscriptions, migrations, activations, fichiers Storage ou production. **Sauvegarde opérationnelle réelle : NON VALIDÉE.**
