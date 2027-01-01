# SCHOOLNET V9 — 5.D-EXT-D : bascule annuelle atomique

## Périmètre

Préparation et qualification en PostgreSQL 17 jetable seulement, sur la
branche existante `feature/schoolnet-v9-lot5d-ext-b-20270101`. Aucun fichier
de migration installé, aucune fusion dans main, aucun endpoint ou bouton
de bascule sur le portail. Le moteur de décision EXT-B et le transport
authentifié EXT-C restent des circuits de préparation séparés et sans
autorisations d'écriture dans le registre des inscriptions.

### Moteur réutilisé et conditions

- Le nouveau candidat SQL privé est gardé par le nom exact de la base
  de test. En mode READ COMMITTED, il prend les verrous nécessaires, puis
  rejoue les contrôles EXT-A/B, vérifie l'acteur central, les mandats, liens,
  versions, événements, classes, capacités, calendrier et l'absence de
  données cibles préexistantes. Le nom exact de l'année suivante et une
  empreinte SHA-256 du plan vérifié sont obligatoires. Le hash n'est pas
  une autorisation. Une empreinte périmée est refusée.
- Les inscriptions source actives deviennent historisées (completed)
  sans changer leur numéro, classe, date, identité ni informations
  administratives. Les nouvelles inscriptions continuantes utilisent le
  générateur officiel de numéro et le début de l'année cible. Les profils
  cohérents sont synchronisés. Un départ ne crée aucune nouvelle
  inscription ni nouvelle affectation.
- Les classes officielles utilisent la table des affectations S3-C et ses
  journaux, avec le responsable approbateur comme auteur de l'affectation
  et l'acteur central comme exécutant journalisé. Le registre libre et
  historique utilise class_students ; ses lignes historiques restent en
  place. Les anciennes affectations officielles sont conservées par année,
  sans modifier les affiliations scolaires. Aucun renouvellement
  d'enseignant, lien familial, admission initiale, frais ou évaluation
  automatique.
- Le garde SG est étendu uniquement dans la proposition SANDBOX_ONLY,
  avec une preuve transactionnelle privée liée à une réinscription
  vérifiée, son dossier source, sa version de décision et son écriture cible
  exacte. Le circuit sg_admission_intents n'est jamais utilisé par la bascule.
  Aucune désactivation de trigger. La capacité, l'année active, le statut
  et la protection contre les transferts génériques demeurent.
- Réutilisation de school_year_rollover_runs et school_year_rollover_audit,
  et reçu privé d'exécution, non modifiable par les rôles applicatifs.
  Unicité de la bascule par source/cible, idempotence même clé et même
  plan/acteur, impossibilité d'écraser une autre opération.
- La recette rejoue la fonction de contrôle S3-C ainsi que le déclencheur
  d'invalidation de l'autorité calendrier S4-E.1 directement depuis les
  migrations déjà existantes, sans réappliquer de migration en production.

## Recettes et clôture technique du candidat

- 1 255/1 255 tests Node réussis dans 125 fichiers (les deux suites
  requérant Auth/DB réels sont laissées à GitHub Actions) ; 5/5 contrats
  statiques EXT-D ; validation des scripts shell.
- [Run initial 53217653505](https://github.com/ramon77777/schoolnet/actions/runs/53217653505)
  au commit `4f5785f2a85de88dfebc2c3434caf13f14160847` : 5/5 jobs,
  15/15 marqueurs EXT-D. Rejeu des précédentes recettes SQL, Auth,
  Storage et navigateur EXT-C.
- [Run renforcé final 53217833009](https://github.com/ramon77777/schoolnet/actions/runs/53217833009)
  au commit `2b7159024f67c4e2c25625411451752ebce0ac99` : **5/5 jobs,
  16/16 marqueurs EXT-D**. Le déclencheur S4-E.1 réel produit deux
  invalidations d’autorité (source/cible), intégralement annulées lors
  de l’erreur injectée ; sauvegarde/restauration et nettoyage revalidés.
  Canonicalisation UTC de l’empreinte et contrôle multi-fuseau réussis.
- 5 élèves fictifs : 2 promotions, 2 redoublements, 1 départ ; 5
  inscriptions historiques conservées (completed), 4 nouvelles
  inscriptions continuantes, 2 nouvelles affectations officielles, deux
  rosters SG/historique. Tous les journaux et les liens existants conservés.
- Refus des privilèges directs, de l'usurpation, d'une empreinte périmée,
  d'une confirmation erronée, d'un mandat retiré, d'une preuve d'audit
  incohérente, d'un dossier ou roster cible existant, de l'écriture
  générique SG et de la modification directe du calendrier.
- Erreur injectée après plusieurs écritures : aucune inscription,
  affectation, année ou trace partielle. Concurrence : expiration de
  verrou contrôlée sans modification des données ; deux transactions
  identiques produisent un seul reçu ; seconde opération différente refusée.
- Après commit, sauvegarde pg_dump de l'état précédant la bascule restaurée
  par pg_restore dans une autre base jetable : empreinte des données
  (registre, profils, décisions, journaux, habilitations) et séquence
  d'inscription identiques. Les deux bases de recette sont supprimées.
  Le rollback transactionnel n'efface pas les valeurs de séquence déjà
  consommées ; un éventuel trou dans la numérotation est normal et ne
  signifie pas un dossier perdu.

## Conservation du projet principal

Comparaison en lecture seule avant/après : empreintes des 3 inscriptions,
5 événements, affectation officielle, années, périmètre R2.5 et ACL R2.5
identiques ; année active 2026-2027. EXT-B et EXT-D absents de production.
Le contrôle de l'epoch S4-E.1 en production est également inchangé.
Main et Vercel production READY au commit
`72172c59921f904808460a4cb62aec3fdf639d2e`.

**EXT-D clôturé techniquement en recette isolée ; non activé.**

## Limites et préparation de mise en service

Il s'agit d'un candidat SQL interne de recette, non d'une bascule
déployée, activée ou testée par des utilisateurs réels. Le verrouillage
global est volontairement conservateur et son impact sur la charge réelle
et les interactions de tous les modules doit être qualifié avant tout GO.
La répétition sauvegarde/restauration porte sur PostgreSQL synthétique,
pas sur un backup hébergé de production. Aucune inversion destructive
automatique après commit n'est proposée : une éventuelle restauration
réelle exige une sauvegarde vérifiée, un plan approuvé et une procédure
de maintenance. Avant activation : qualification sur catalogue de
préproduction complet (incluant effets intermodules), transport
opérationnel avec session vérifiée et autorisation distincte du
propriétaire pour fusionner, déployer et activer.
