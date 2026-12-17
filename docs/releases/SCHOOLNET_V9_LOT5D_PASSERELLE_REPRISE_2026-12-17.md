# SCHOOLNET V9 — Lot 5.D, reprise authentifiée en recette

## Périmètre
Reprendre un dossier du registre central de l'année précédente dans l'année déjà ouverte. Aucun changement de calendrier, aucune inscription réelle. La classe officielle du collège reste hors de ce parcours. Le premier raccordement traite un dossier unique; les cas multi-dossiers restent en simulation.

## Architecture candidate
- `AdminYearRollover` conserve le contrôle admin réel / démo interdite, puis passe une fonction de confirmation facultative au panneau de reprise.
- Garde Vite cumulant DEV, origine 127.0.0.1:5173, URL Supabase http://127.0.0.1:54321 et flag de recette explicite `isolated-ci`. Aucune activation dans les builds de production.
- Date explicite pour promotion/redoublement, confirmation, chargement, reçu vérifié, refus affichés. Un identifiant d'opération et un contenu figés pendant les reprises d'une même requête; décisions bloquées après le premier essai. Actualiser après le résultat. Rien n'est écrit par la simple simulation.
- POST même origine, Bearer provenant de Supabase Auth, pas de cookies ou d'identité déclarative. Le candidat HTTP CI vérifie le token auprès de GoTrue `/user`, puis compare le sujet et la session, sans utiliser user_metadata. Le SQL privé verrouille la session, valide l'expiration et le rôle en base, puis appelle la transaction déjà qualifiée. Refus génériques, aucune clé de service côté client.
- Le serveur HTTP et son adaptateur psql propriétaire sont STRICTEMENT réservés à la CI jetable. Le SQL est en scripts de recette et propositions, sans nouveaux GRANT API. Aucune route Vercel, aucune fonction Edge publiée, aucun changement de config.toml.

## Recettes
- 20 contrats Node du transport: désactivation en production, données/reçus stricts, refus et sessions, montage et confirmation.
- CI: compilation du frontend, 21 scénarios numérotés sur GoTrue réel Docker (mot de passe, JWT, révocation, droits, concurrence, deux inscriptions protégées); la précédente suite 28 contrôles SQL et 45 tests reste dans un job indépendant.
- Les comptes sont fictifs; le rôle central est déterminé dans la base, jamais dans les métadonnées éditables. Aucun secret hébergé ou dossier réel.
- Observer les résultats GitHub Actions pour qualifier; les nombres ci-dessus sont des cas prévus, pas des résultats anticipés.

## Conditions avant une livraison
La passerelle n'est pas un service de production. Il reste la qualification du proxy Vite candidat et le raccordement API au runtime local complet, la recette navigateur de l'écran entier avec compte admin authentique, la compatibilité avec le schéma complet et les anciens RPC, un adaptateur serveur à privilèges minimaux, le choix de la date effective et l'accord spécifique de mise en production. La PR #15 reste en brouillon, sans fusion.
