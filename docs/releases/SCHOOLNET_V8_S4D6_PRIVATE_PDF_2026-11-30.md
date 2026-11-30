# SCHOOLNET V8 / S4-D.6 — Bulletin PDF privé, non publié

**30 novembre 2026 — expérience technique isolée ; pas de conformité réglementaire ni activation scolaire.**

## Réalisation candidate

À partir du circuit déjà éprouvé dans les PR #78/#79, un opérateur serveur **local seulement** peut préparer un bulletin au format **PDF A4** à partir d'un instantané scolaire approuvé, immuable et lié à une révision précise. Le PDF porte un avertissement **SPÉCIMEN / NON SIGNÉ / NON PUBLIÉ** ; la charte du bulletin officiel reste à valider.

Le système comporte :
- générateur de PDF purement serveur (aucun export depuis le navigateur) ;
- vérification de l'état approuvé, de la séparation demandeur/décideur, de l'appartenance et du mandat scolaire **actifs** ;
- vérification de l'empreinte \`source_digest\` et comparaison de la projection actuelle avec le snapshot approuvé avant toute génération ;
- contrôle des matières, des coefficients et de la moyenne pondérée, refus si une matière manque ;
- numéro \`document_revision\` et empreinte SHA-256 du PDF ;
- rangement dans **Supabase Storage local**, bucket \`schoolnet-v8-s4d6-private-lab\` créé avec \`public=false\`, sans politique d'accès client ;
- registre SQL privé \`schoolnet_private.school_bulletin_v2_pdf_artifacts\` en lecture interdite aux comptes \`anon\`/\`authenticated\`, non modifiable via un déclencheur immuable ;
- chemin incluant le périmètre scolaire, le dossier, la révision et les empreintes ; \`upsert=false\`, prévention de tout remplacement silencieux ;
- second appel idempotent : vérification des octets enregistrés et du hash, sans nouvel upload ni changement de statut du bulletin.

### Pourquoi un opérateur serveur distinct ?

L'interface Vite ne reçoit **jamais** une clé \`service_role\` ou des données brutes de snapshots. Le script \`scripts/schoolnet-v8-s4d6-private-pdf.mjs\` lit le contexte strict du Supabase **Docker local** (API \`http://127.0.0.1:55421\` et conteneur de base attendu) et ne fonctionne pas sur un hôte distant. Il n'est pas routé dans l'application Web. Aucune clé n'est écrite dans le dépôt ni exposée à un navigateur.

Le stockage privé est réservé au **laboratoire**. La stratégie finale en production (Edge Function / service de génération, permissions, signature, chiffrement, audits et cycle de vie des documents) restera un jalon séparé. Aucun bucket réel n'est créé sur Supabase principal.

### Scénario réel de CI, données fictives exclusivement

La CI exécute successivement :
1. Tests initiaux Auth/JWT/PostgREST du maker/checker S4-D.3l.
2. Correction d'une note **fictive** en Docker, nouveau snapshot V2 et nouvelle approbation S4-D.5.
3. Génération du PDF de **révision 2**, dépôt dans un **bucket privé** via client serveur local et vérification de l'empreinte SHA-256.
4. Requêtes directes Storage depuis \`anon\` et \`school_admin\` **refusées** ; création d'URL signée refusée ; aucune permission au parent/élève.
5. Contrôle des doublons, conservation du manifeste, refus d'un cas non approuvé, registre immuable et refus de régénération si les notes changent après approbation.
6. Confirmation de **zéro événement \`publication_executed\`**, zéro PDF public, zéro bulletin \`published\`.

Un test supplémentaire crée un PDF purement synthétique à plusieurs pages, le rend en images PNG via Poppler et vérifie la géométrie **A4** et l'extraction de texte.

### Sécurité et limites

Le PDF est un **document de travail non officiel**. Les mentions réglementaires, signataires, appréciations, rangs, décisions et logos ne sont pas inventés ; seuls les champs présents dans la projection scolaire fictive validée sont affichés. Aucune diffusion, impression depuis l'espace famille, signature, publication ou retrait n'est activée.

**Point d'attention en production :** un bucket \`private\` n'est pas en soi une politique de publication. Les URL signées restent utilisables jusqu'à expiration et l'accès par JWT peut être mis en cache. Notre laboratoire **ne crée aucune URL signée**, n'accorde aucune politique RLS de téléchargement et refuse les clients ordinaires. Toute consultation future exigera une vérification à la demande.

PR empilée sur #79 (et #78/#77/#76). PR #74 matières locales et #75 présences restent indépendantes. \`main\`, Vercel, données scolaires et Supabase principal inchangés ; sauvegardes R2 toujours en pause.

## Utilisation

Aucune action locale demandée à l'utilisateur : l'intégration CI GitHub vérifie le laboratoire. Pour une démonstration ultérieure, choisir uniquement un **Supabase local Docker vierge**, puis exécuter le script d'initialisation de laboratoire et l'outil serveur avec l'UUID d'un dossier **fictif approuvé**. Ne jamais exécuter ce SQL sur Supabase hébergé ni transmettre des clés de service ou les PDF des élèves.
