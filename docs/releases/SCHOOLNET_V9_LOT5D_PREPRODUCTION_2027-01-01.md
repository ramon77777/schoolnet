# SCHOOLNET V9 — 5.D, recette finale de préproduction reconstituée

**Verdict : GO recette technique isolée ; NO GO bascule réelle en l'état.**

## Périmètre et preuves

- Branche candidate existante : `feature/schoolnet-v9-lot5d-ext-b-20270101`.
- Commit qualifié : `76d65593970561968407a08ddee3f1df15334ebe`.
- [GitHub Actions 53218751304](https://github.com/ramon77777/schoolnet/actions/runs/53218751304) :
  5/5 jobs réussis. [Job Auth, navigateur et préproduction](https://github.com/ramon77777/schoolnet/actions/runs/53218751304/job/164804154599) :
  10/10 marqueurs EXT-C et 9/9 marqueurs PREPROD.
- Régression locale : 1 255/1 255 tests réussis ; build réussi ; lint
  sans erreur, 12 avertissements React/eslint et avertissement Vite de
  taille de bundle, non traités dans ce cycle centré sur 5.D.
- Catalogue principal audité sur 19 tables (15 publiques, 2 Auth, 2
  privées). Réutilisation du moteur et des fixtures
  5.D, des définitions des déclencheurs du registre, de protection des
  profils, des liens familiaux, de l'intégrité S3-C et de l'epoch S4-E.1.
  La fixture enrichie reprend les colonnes, contraintes, indexes et
  déclencheurs sélectionnés du périmètre, sans données réelles.
- Bac à sable hébergé incomplet : registre des inscriptions notamment
  absent. Aucune modification de ce bac ni de la production. Recette
  PostgreSQL 17 + GoTrue v2.199.0 sur une base CI jetable ; ce n'est pas
  un clone complet de la production ni un test de son infrastructure.

## Résultats repères

| Critère | Résultat constaté |
|---|---:|
| Dossiers source entièrement fictifs | 1 000 |
| Dossiers officiels / SG / historiques | 500 / 300 / 200 |
| Événements décisionnels versionnés | 2 300 |
| Promotions / redoublements / départs | 800 / 100 / 100 |
| Inscriptions source historisées | 1 000 |
| Inscriptions cibles créées | 900 |
| Affectations officielles cibles | 450 |
| Liens roster SG/historiques cibles | 450 |
| Audit de passage | 1 000 lignes |
| Événements de statut source | 1 000 |
| Invalidation S4-E.1 (année source/cible) | 2 |
| Reçus d'exécution | 1 |
| Permis résiduels | 0 |
| Lecteurs concurrentiels | 20 |
| Lectures observées / états incohérents | 5 434 / 0 |
| Lecture p95 | 2 ms |
| Préparation des données et décisions | 3,762 s |
| Plan vérifié | 1,000 s |
| Exécution (inclut 300 ms de maintien de transaction) | 2,924 s |

Ne pas extrapoler ces temps à la charge d'un hébergement réel. Le
scénario couvre la cohérence transactionnelle et les principales
interactions du registre ; il ne constitue pas un benchmark complet
des interfaces, des fournisseurs externes ni de tous les modules V9.

## Sécurité et conservation

La fonction annuelle refuse désormais aussi les comptes soft-deleted
et anonymes ; les trois cas (suppression logique, anonymat, suspension)
sont testés après approbation des décisions. L'ancienne inscription
active, le plan périmé et la session GoTrue révoquée bloquent l'exécution.
Le rejeu de la clé vérifiée retourne le même reçu. Seul l'opérateur
central authentifié de recette utilise le moteur SQL réservé au
propriétaire ; aucun bouton ni endpoint d'exécution publique.
L'historique, les liens familiaux, affiliations, classes, affectations
d'enseignant, journaux décisionnels et identités ont conservé leurs
empreintes ; deux événements d'invalidation du calendrier sont créés.
Les bases et comptes fictifs sont détruits ; le job confirme la
suppression de la base.

## Production : contrôles en lecture seule

- Registre : 3 dossiers, 5 événements, 3 liens de roster, 1 affectation
  officielle. Empreintes avant/après identiques, ainsi que années,
  périmètre et ACL R2.5, epoch S4-E.1. Candidat d'exécution absent.
- `main` et Vercel production READY :
  `72172c59921f904808460a4cb62aec3fdf639d2e`.
- Année active 2026-2027 (2 inscriptions actives, 4 classes).
- Année 2027-2028 existe, sans classe ni inscription.
- Année 2025-2026 inactive avec 1 inscription toujours active : anomalie
  à examiner et à rapprocher explicitement. Aucune correction
  automatique et aucune modification historique autorisée par ce cycle.

## Décision et suite

Lot 5.D EXT-A/B/C/D et recette finale : clôture **technique isolée**.
L'activation opérationnelle reste distincte : préparer les classes
2027-2028 selon les périmètres, décider individuellement de l'anomalie
historique, valider la sécurité de la version installable et les
interactions de l'hébergement, sauvegarde et restauration, puis
autorisation explicite de livraison dormant et de lancement. Ne pas
installer les scripts SANDBOX_ONLY en production. Aucune fusion,
migration, activation R2.5 ou modification des inscriptions existantes
dans ce cycle.
