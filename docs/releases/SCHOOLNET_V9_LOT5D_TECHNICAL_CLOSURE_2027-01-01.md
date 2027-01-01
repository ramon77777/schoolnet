# SCHOOLNET V9 — Lot 5.D : clôture de la recette technique historique

**1er janvier 2027 — décision : recette technique du périmètre legacy validée.**
Aucune migration sur une base hébergée, aucune inscription ni activation R2.5
modifiée. Pas d'ouverture du module aux utilisateurs.

## Preuves vérifiées

- [Commit de publication initial](https://github.com/ramon77777/schoolnet/commit/c2291921d3cc092f8eda902e58de93d344c4fd75),
  [recette 53184152481](https://github.com/ramon77777/schoolnet/actions/runs/53184152481) : 3/3 tâches réussies.
- [Commit de qualification complète](https://github.com/ramon77777/schoolnet/commit/eb3badf3687a1c3eee499f7c09957e2dca3a32cf),
  [recette 53184389922](https://github.com/ramon77777/schoolnet/actions/runs/53184389922) : 4/4 tâches réussies.
- L'arbre de chaque commit distant a été comparé avec l'arbre local avant mise
  à jour fast-forward de main. Vercel a automatiquement compilé les deux
  commits sur l'environnement existant ; dernier statut READY.
- 100/100 contrats Node de registre, transport, TLS et passerelle ; 1 191/1 191
  contrôles de régression locale (119 fichiers de test, test Auth exigeant des
  services jetables non inclus dans ce scan). Les 100 et 1 191 ne s'additionnent
  pas : recouvrement de tests.
- 28 contrôles PostgreSQL de reprise (dont concurrence), 18 de bascule, 4
  nouveaux contrôles de coexistence SG, et 1 contrôle ACL V9 sur sentinelles :
  51 contrôles SQL identifiés.
- 16 contrôles de la recette intégrée réel Auth GoTrue / pg / Storage binaire
  dans des conteneurs jetables, avec le handler effectivement livré dans le
  dépôt ; 31 tests du handler et de connexion déjà inclus dans les contrats.
  Le délai de gel de deux heures est simulé dans cette recette, pas attesté
  en production. Refus DDL et Storage sans autorisation vérifiés.
- Les journaux des jobs confirment promotion, redoublement, départ, atomicité,
  idempotence, rôles et ACL, protection du fichier historique, vérification
  des références, refus suppression/remplacement, et retrait des accès.
  Les conteneurs ont été arrêtés ; aucun participant ou dossier réel utilisé.

## Incompatibilité V9 corrigée

La bascule historique change le calendrier global ; elle interdisait les
classes officielles mais pas explicitement les groupes libres vides.
Le candidat 5D-A+B bloque désormais une bascule si les années source ou
cible comportent un groupe libre, même sans apprenant. L'insert et le
roster du registre libre restent soumis aux trois vrais triggers SG-2/3.
Les corps SQL de ces trois fonctions ont été comparés au catalogue
hébergé (lecture seule) : identiques. Les tests rejouent leurs définitions
depuis la migration versionnée, avec leur révocation de privilèges.
La reprise historique individuelle coexiste avec les inscriptions SG et
les affectations officielles, sans les toucher ; aucune classe libre ou
officielle ne peut servir de cible par ce moteur.

Le candidat DDL historique a été régénéré à l'identique en CI et testé
avec les propriétaires gérés Auth/Storage simulés, le vrai service Auth
et le vrai service Storage isolés. Deux fonctions sentinelles R25 fictives
ont permis de vérifier que les droits existants ne changent pas lorsque
l'isolation de la passerelle est testée. Ce test ne reproduit pas
l'intégralité du circuit R25 et n'autorise aucun changement d'ACL global
sur une base hébergée.

## Préservation de l'environnement principal

Relevé identique avant et après les publications (même requête dans
`supabase/verification/lot5d_v9_readonly_fingerprints.sql`) :

| Contrôle | Avant | Après |
|---|---:|---:|
| Inscriptions | 3 | 3 |
| Événements | 5 | 5 |
| Affectations | 3 | 3 |
| Année courante | 2026–2027 | 2026–2027 |
| Empreinte complète inscriptions | identique | identique |
| Empreinte complète événements | identique | identique |
| Empreinte complète affectations | identique | identique |
| Empreintes périmètre et ACL R2.5 | identiques | identiques |
| RPC de reprise / table de bascule | absentes | absentes |

## Limites et décision de suite

Le moteur et la recette **du registre historique legacy** sont validés.
Ce n'est pas une activation opérationnelle. Le candidat de reprise et
la bascule annuelle historique demeurent non installés. L'interface de
réinscription est en mode simulation ; la confirmation serveur en
production et l'accès à la bascule annuelle ne sont pas ouverts.
Le contrat historique de bascule nécessite une passerelle de confiance
distincte pour une utilisation future : ne pas réutiliser les anciennes
RPC publiques. La bascule globale des établissements et des groupes
libres doit disposer de son propre circuit de décision documenté ; elle
est volontairement bloquée par le moteur historique.

Avant toute ouverture : revue de l'ACL globale sur le catalogue V9 complet,
sauvegarde/restauration vérifiée des données et fichiers, TLS réellement
qualifié Vercel vers Supabase, acquisition du verrou/mandat et contrôle
Storage hébergé, autorisations distinctes. Pas de modification de
l'activation R2.5, pas de recrutement d'élèves réels pour clôturer la QA.
