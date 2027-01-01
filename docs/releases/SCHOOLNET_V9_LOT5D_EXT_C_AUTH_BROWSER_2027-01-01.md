# SCHOOLNET V9 — 5.D-EXT-C : raccordement et recette authentifiée

Statut : recette fonctionnelle validée en environnement jetable, sans activation.
Branche : `feature/schoolnet-v9-lot5d-ext-b-20270101`.
Autorisation : publication sur cette seule branche et exécution dans GitHub Actions, sans fusion, migration hébergée ni activation.

## Périmètre et architecture

- Réutilisation du composant de décisions EXT-B, son adaptateur et les contraintes SQL EXT-A/EXT-B ; écran de recette séparé du routage production.
- Passerelle locale HTTP et PostgreSQL à rôle dédié : la vérification GoTrue du JWT précède toute lecture des claims. Contrôle de la session réelle et de son expiration en base, aucun acteur ni rôle choisi par le navigateur. Seules quatre opérations privées de lecture/préparation sont autorisées. Le rôle de passerelle ne peut ni accéder aux tables métier ni appeler directement les fonctions privées d'EXT-B.
- Réutilisation des fixtures PostgreSQL 17, de GoTrue v2.199.0 et des contrôles SG existants. Le workflow démarre la vraie Auth sur une base jetable, crée uniquement des comptes de recette, puis lance Chromium et le composant React via le serveur Vite local.
- Déconnexion réelle : confirmation de la réponse GoTrue, fermeture de la session locale et refus (HTTP 401) de la réutilisation de chaque jeton fermé. Le retrait d'un mandat est également contrôlé à chaque accès.

## Preuves de qualification

Tests locaux : 1 250/1 250 dans 124 fichiers ; 24/24 contrats ciblés (20 EXT-B + 4 nouveaux contrats de passerelle). Lint ciblé et TypeScript strict de l'écran candidat réussis.
Trois exécutions CI complètes réussies (5/5 jobs chacune), dont les deux dernières incluent les contrôles renforcés de déconnexion :
- [Première recette](https://github.com/ramon77777/schoolnet/actions/runs/53215623235) — commit `9d19e845b7150f7fd80f257f4e5620cce629ace0`.
- [Recette renforcée](https://github.com/ramon77777/schoolnet/actions/runs/53215828423) — commit `21c105713c85e87c6b07f0733da6edd9cf8b43c7`.
- [Recette finale et contrôles statiques intégrés au CI](https://github.com/ramon77777/schoolnet/actions/runs/53216045738) — commit `5f44c7315e5949a50c88d899dcdc7d69b8a7f950`, 5/5 jobs et 10/10 marqueurs EXT-C.

Les dix points de contrôle EXT-C sont réussis :
1. Passerelle privée et rôle SQL minimal.
2. Jetons, rôles, origine et opérations non autorisés refusés.
3. Responsable A : navigateur, isolation et version périmée.
4. Responsable B : décision propre à son établissement.
5. Administration centrale : contrôle de préparation incomplet.
6. Famille liée : confirmation et accès croisés refusés.
7. Vérification administrative et plan global sans bascule.
8. Sessions révoquées, mandats révoqués, restauration d'un mandat fictif.
9. Historique versionné, empreintes métier intactes, aucune erreur navigateur.
10. Comptes et données fictifs retirés, catalogue initial retrouvé.

## Conservation de la production

Vérification strictement en lecture seule : empreintes avant/après identiques (3 inscriptions, 5 événements d'inscription et 3 affectations) ; année active 2026-2027, activation R2.5 et ACL inchangées ; registre EXT-B et passerelle EXT-C absents de la production. Main et le déploiement Vercel production READY restent au commit `72172c59921f904808460a4cb62aec3fdf639d2e`. Aucune inscription réelle, migration, fonction ni configuration de production modifiée pendant cette recette.

## Limites et suite

La recette navigateur est automatisée dans un environnement isolé ; ce résultat n'est pas une recette manuelle sur le portail principal et ne qualifie pas un déploiement en production. Le candidat n'est ni routé ni activé sur le portail réel.
EXT-D : préparer et qualifier la bascule atomique, sans duplication de l'admission SG, avec garde d'intégrité, concurrence, historique et retour arrière. Autorisation distincte avant toute modification ou activation en production.
