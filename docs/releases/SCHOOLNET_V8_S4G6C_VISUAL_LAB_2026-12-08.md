# S4-G.6-C — laboratoire visuel isolé (08/12/2026)
Base 539d099a ; qualification technique 2455557e 7/7 CI acquise. Pas de GO principal.

## Usage
Depuis la racine du dépôt, avec dépendances npm déjà installées :
node node_modules/vite/bin/vite.js --config tests/s4g6c-visual/vite.config.mjs
Ouvrir exclusivement http://127.0.0.1:5176/ ; port strict. Une page distincte, données fictives, aucun .env, aucun compte, aucun mot de passe. Sélecteur d'acteur, état en mémoire réinitialisé au rechargement. Ne pas lancer la configuration Vite principale pour cet essai. Le laboratoire n'est pas compilable en build et ne fait pas partie des routes produit. Ne pas déployer. Aucune action sur PC avant instruction groupée.

## Frontière
Les vrais composants HostedPublicationPilotPage, hostedPublicationModel et index.css sont chargés. Alias Vite dédiés pour AuthProvider et hostedPublicationApi uniquement; transport simulé, CSP locale, blocage de chargement des modules d'auth/API réels, aucun identifiant réel. Aucun changement src, .env, Vercel, routes ou SQL. Les capacités sont celles du registre proposé. La fixture ne constitue pas une authentification réelle, ni une preuve de mandat SQL. Le PDF ASCII synthétique est créé en mémoire, pas de PDF hébergé; téléchargement blob et comparaison SHA dans navigateur. Les recettes SQL/Edge réelles isolées restent distinctes.

## CI dédiée
Playwright 1.56.1 installé uniquement dans RUNNER_TEMP, Chrome du runner, pas de changement package.json/lock du produit. Parcours navigateur desktop 1280px/mobile 390px : avant publication, rôles, confirmation, demande, publication, deux téléchargements fictifs identiques, témoins, retrait motivé et absence après retrait, non-republication même révision, absence de requêtes externes et d'état persistant. Captures synthétiques seules en artefact CI 7 jours, aucun fichier personnel. Vérification de largeur, pas un audit exhaustif accessibilité ou visuel humain. Ne pas revendiquer succès avant CI. La recette hébergée F1-F10 reste à réaliser après sauvegarde/restauration, GO SQL/Edge et habilitations.
