# S4-E.2-C — Qualification et verrou de mise en service

Ce sous-lot est candidat uniquement. Aucune migration ni Edge Function de production ne doit être déployée avant qualification réelle.

## Règle de révocation
- Chaque admission utilise une identité liée à la session Supabase et un nom de salle propre à la génération.
- Les droits sont vérifiés côté serveur ; le worker traite les droits devenus invalides et les annulations. Une révocation retire toute l'ancienne salle (y compris les autres participants), qui ne sera jamais recréée. Les personnes habilitées peuvent reprendre la même séance après confirmation de fermeture.
- Le worker ne valide pas une réponse inconnue : expulsion Daily, présence nulle, suppression exacte et double constat d'absence. L'échéance fournisseur de dix minutes au maximum est un filet de sécurité indépendant du navigateur, pas une promesse d'expulsion instantanée si le fournisseur est indisponible.
- Une reprise nécessite une nouvelle autorisation ; le navigateur n'archive jamais le jeton. Le lecteur peut nécessiter une reconnexion à l'échéance du bail.
- Un worker non sain bloque les nouvelles admissions après deux minutes. Un échec fournisseur est conservé et réessayé.

## Recette réelle obligatoire
Le script `tests/s4e2-live/provider-rehearsal.mjs` est volontairement désactivé dans la CI ordinaire. Il exige un domaine Daily **de recette distinct**, des secrets injectés dans l'environnement local et Chromium Playwright. Pas de secrets dans Git ou dans la conversation. Le script refuse le domaine de production, crée deux salles privées aléatoires, utilise deux identités sans données scolaires, vérifie la présence réelle, l'expulsion, le refus de l'ancien jeton, une nouvelle salle et l'expulsion par expiration, puis supprime ses seules salles. Dans une copie de travail de la branche :
```sh
npm ci
npm install --no-save --package-lock=false playwright
npx playwright install chromium
# Injecter DAILY_QA_API_KEY et DAILY_QA_DOMAIN via un gestionnaire de secrets.
node tests/s4e2-live/provider-rehearsal.mjs
```
Exiger le marqueur `S4E2_REAL_PROVIDER_PASS` et le nettoyage. Le script ne couvre pas à lui seul le cron ou le parcours V2 complet : dans un projet Supabase de recette, installer A+B+C, configurer la fonction existante et le worker, vérifier l'expulsion d'un participant réel de test après retrait d'habilitation, et la reprise des autres comptes. Relever les temps de détection et fermeture. Vérifier les notifications et l'absence d'accès Parent à la vidéo.

## Déploiement (après accord distinct)
- PostgreSQL de production : pg_cron et Vault présents ; pg_net absent à la vérification du 28/12/2026. Installer pg_net uniquement après accord, valider ses droits et les limites d'exécution.
- Configurer les trois entrées Vault et le secret Edge (voir `s4e2_live_scheduler_CANDIDATE_ONLY.sql`). Aucun secret dans Git. Utiliser un JWT compatible avec le verrou Edge existant verify_jwt=true.
- Installer le candidat de planification uniquement après recette. Contrôler le heartbeat, les échecs, les files de fermeture et les limites avant autoriser la production. Ne pas modifier les horaires et jobs existants. Si échec: laisser V2 fermé, conserver V1 et ne pas fusionner.
