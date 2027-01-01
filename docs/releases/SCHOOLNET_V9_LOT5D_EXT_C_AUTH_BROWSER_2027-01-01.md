# SCHOOLNET V9 — 5.D-EXT-C : raccordement et recette authentifiée

Candidat isolé sur la branche EXT-B existante, autorisé pour GitHub Actions seulement. Ni fusion, ni migration hébergée, ni activation de la bascule.

- Réutilisation du composant de décisions EXT-B, son adaptateur et les contraintes SQL EXT-A/EXT-B ; écran de recette séparé du routage production.
- Passerelle locale HTTP et PostgreSQL à rôle dédié : la vérification GoTrue du JWT précède toute lecture des claims. Contrôle de la session réelle et de son expiration en base, aucun acteur ni rôle choisi par le navigateur. Seules quatre opérations privées de lecture/préparation sont autorisées. Le rôle de passerelle ne peut ni accéder aux tables métier ni appeler directement les fonctions privées d'EXT-B.
- Réutilisation des fixtures PostgreSQL 17, de GoTrue v2.199.0 et des contrôles SG existants. Le workflow démarre la vraie Auth sur une nouvelle base jetable, crée uniquement des comptes de recette, puis lance Chromium et le composant React via le serveur Vite local.
- Qualification prévue : refus d'accès, séparation des deux établissements et des familles, vérification des versions, proposition/confirmation/vérification centrale, plan sans bascule, révocations, empreintes métier et nettoyage des données générées. Les droits et les sessions sont contrôlés dans le runtime isolé, pas dans un service hébergé.
- Tests locaux : 24/24 (20 contrats EXT-B + 4 nouveaux contrats passerelle), TypeScript des composants et du candidat réussi. La recette navigateur/GoTrue ne peut être déclarée réussie qu'après lecture des résultats CIActions.
