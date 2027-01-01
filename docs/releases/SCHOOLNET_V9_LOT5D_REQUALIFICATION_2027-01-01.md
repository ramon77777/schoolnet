# SCHOOLNET V9 — Lot 5.D : reprise et requalification technique (01/01/2027)

## Décision

Lot 5.D **en finalisation**, pas clôturé opérationnellement. Reprise du moteur et des
recettes déjà développés, sans modifier les inscriptions ou activations actuelles.
Le candidat de réinscription historique et le candidat de bascule annuelle sont
bien deux opérations distinctes. Ni l'un ni l'autre n'est installé en production.

## Provenance et contenu

- Main GitHub observé avant travail : `d2f24b2ade499fcdffec2344145d440876e06255`.
- Arbre local de départ identique ; commit local `0d89652c83f7cc291229d6757c7acab290b3bfbc`.
- Source historique récupérée par SHA GitHub exact : `ec1f27f6f9fded691fdee7ed07b88adc1efbd211`.
- Livraison UI/passerelle désactivée préexistante : `e88335fb8a4126b9bd1c36acd0fa89da88c5741f`.
- Le [run historique 50024448549](https://github.com/ramon77777/schoolnet/actions/runs/50024448549)
  est réellement terminé avec succès (6/6 jobs : PostgreSQL, Auth/HTTP,
  Chromium, compilation réelle, passerelle/Storage, DDL/rôles/Storage).
- Scripts de livraison et preuves d'origine hors `supabase/migrations`,
  dans `release-candidates/lot5d-year-recovery/production`, `supabase/proposals`
  et `scripts/lot5d`. Le workflow historique est archivé `.yml.example` et non activé.
  L'ancien overlay/patch vise l'ancien main : ne pas le rejouer sur main actuel.
- Deux garde-fous ajoutés à la fixture et au candidat consolidé 5D-A+B :
  refus si la base n'est pas celle de recette jetable prévue. Les propositions de
  reprise du 17/12 conservent leur garde d'origine. Le brouillon A redondant
  n'a pas été réintroduit.

## Résultats de ce cycle

- 73/73 tests locaux originaux du registre, du transport et de TLS, sur le code actuel.
- 27 tests du véritable fichier `server/lot5d/handler.mjs`, avec Auth et PostgreSQL
  simulés : refus origine/type/taille/méthode, validation de l'identité et session,
  requête paramétrée, gestion des erreurs SQL, absence de reçu, refus par défaut.
  Deux échecs initiaux (réponse Auth ou claims JWT nuls : 503 au lieu de 401), corrigés.
  Total ciblé : 100/100 après correction.
- Régression automatisée locale : 119 suites de fichiers, 1191/1191 tests réussis.
  Le test intégration Auth réel exigeant GoTrue et PostgreSQL jetable est exclu
  de ce scan et non présenté comme exécuté dans ce cycle.
- Lint : 0 erreur, 12 avertissements préexistants. Compilation Vite réussie ;
  avertissement de taille de bundle préexistant.
- Nouveau workflow manuel `schoolnet-v9-lot5d-isolated.yml` : contrats, reprise
  SQL et concurrence, bascule annuelle SQL. Un seul checkout, aucun secret
  hébergé, services PostgreSQL 17 distincts sur 127.0.0.1. Validation statique des
  références ; exécution GitHub **en attente**. Ne pas activer automatiquement le
  workflow historique (références à l'ancien main et anciennes contraintes).
- Aucun PostgreSQL/psql/Docker local disponible. Pas de contournement du nom de
  base ni d'installation temporaire de rôles/DDL dans Supabase. Pas de nouvelle
  recette Storage réelle, ni de test TLS Vercel→Supabase effectué ce jour.

## Préservation et compatibilité

Lecture seule du catalogue de production à la fin : 3 inscriptions, 5 événements,
3 affectations, année active 2026–2027. RPC `recover_lot5d_release` absente,
table `school_year_rollover_decisions` absente, aucun rôle LOT5D de passerelle.
Les volumes sont identiques au relevé de départ. Aucun SQL d'écriture, aucun
changement de profil, inscription, année ou périmètre R2.5 effectué.

La livraison SQL originale du 17/12 ne doit pas être appliquée telle quelle :
les 28 fonctions SECURITY DEFINER publiques avec EXECUTE à PUBLIC observées
aujourd'hui ne correspondent plus aux 31 du 17/12. Le périmètre R2.5 pilote est
aujourd'hui ouvert de façon contrôlée et ne doit pas être refermé ni élargi ;
les anciennes vérifications globales « zéro RPC R2.5 accessible » doivent être
remplacées, dans une qualification ultérieure, par comparaison des ACL et scopes
avant/après, sans écriture. Le fichier 03 traite des privilèges globaux et nécessite
une autorisation/revue distincte. La réinscription candidate 5.D est limitée au
registre historique legacy ; elle refuse les classes officielles d'établissement.
Le passage annuel 5D-A+B est lui aussi limité au périmètre legacy, et requiert
une passerelle sécurisée distincte : ne pas réactiver les anciennes RPC publiques.
Les circuits établissement/Schoolnet Général doivent être qualifiés séparément.

## Suite avant clôture

1. Livraison technique du paquet de recette après accord, exécution du workflow
   manuel et qualification des requêtes sur catalogue V9 actuel (fixtures fictives).
2. Revue ciblée des nouvelles contraintes et du cloisonnement multi-tenant,
   droits Storage restrictifs, préservation R2.5 et architecture du passage annuel.
3. Sauvegarde/restauration vérifiée, qualification TLS/Storage en environnement
   autorisé, autorisation spécifique pour installer en mode dormant ; aucun
   mandat/flag ni inscription réelle. La simulation sur données fictives suffit
   pour la clôture technique, sans établissement réel à recruter.

Pas de migration de production, pas de push, pas de déploiement, pas d'activation.
