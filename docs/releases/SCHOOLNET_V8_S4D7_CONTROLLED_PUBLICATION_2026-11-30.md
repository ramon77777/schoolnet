# SCHOOLNET V8 — S4-D.7 / Publication contrôlée, accès privé famille et retrait

**30 novembre 2026 — UNIQUEMENT sur Supabase Docker jetable, aucune activation de publication réelle.**

## État technique

Cette PR reprend la PR #80 (PDF A4 privé, SHA-256), elle-même empilée sur #79 (révision 2), #78 (mandats et JWT), #77/#76. Le flux des décisions D1–D7 déjà validées est conservé **sans double machine à états**.

Le nouveau contrat SQL de laboratoire \`tests/s4d3o/disposable-controlled-publication.sql\` permet, à titre de test :
- \`publication_executed\` : transition \`authorized_for_publication\` → \`published\`, **uniquement** pour un responsable d'établissement ayant un mandat \`execute_publication\` explicite et actif, avec un instantané approuvé, validé par un second responsable, la permission d'autorisation distincte toujours valide, et un PDF privé réellement déposé dans Storage. Vérification de la projection scolaire actuelle et des empreintes avant émission.
- \`publication_revoked\` : transition \`published\` → \`withdrawn\`, **uniquement** avec un mandat \`withdraw\` distinct, un motif de 5 à 2 000 caractères et audit append-only. Le statut et le motif sont conservés ; aucun fichier ni historique n'est supprimé.
- Rejeu idempotent et concurrence verrouillée \`FOR UPDATE\`, version attendue, refus inter-établissement, contrôles de mandats **avant** les relectures idempotentes. Aucun rôle technique ne confère un pouvoir automatiquement.

## Contrôle des familles

La relation parent–élève autorisée dans SCHOOLNET repose sur **\`public.parent_links\`**, et non sur \`profiles.child_ids\`. Le laboratoire crée une version minimale de cette table sur **base vierge uniquement**, avec une liaison fictive parent A → élève A3. Aucun ajout ou remplacement de cette table n'est réalisé dans Supabase principal.

Le lecteur SQL \`public.schoolnet_v8_s4d7_read_document(uuid)\` :
1. exige un vrai JWT \`auth.uid()\` et un bulletin à l'état \`published\`, **non retiré** ;
2. vérifie l'identité de l'élève et une affectation scolaire active pour la classe et l'année de ce document ;
3. autorise soit l'élève lui-même (\`student\`), soit un parent (\`parent\`) possédant une relation actuelle dans \`parent_links\` ;
4. retourne seulement les métadonnées minimales nécessaires à la consultation, **jamais le chemin Storage privé**.

Le serveur expérimental Node \`scripts/schoolnet-v8-s4d7-private-gateway.mjs\` écoute uniquement \`127.0.0.1:55977\`. Il accepte un GET authentifié par l'en-tête JWT, vérifie le compte dans GoTrue et appelle le lecteur SQL **avant et après** la lecture des octets privés, puis contrôle \`SHA-256\` et la taille. Il ne renvoie ni URL publique/signée, ni clé \`service_role\`. Chaque transfert porte \`Cache-Control: no-store\` et \`Content-Disposition: attachment\`.

**Sécurité** : le document reste inaccessible depuis \`storage/v1/object/authenticated\`, \`public\` ou \`sign\` par les JWT des parents/élèves. Le passerelle ne fonctionne pas sur un serveur public : port réservé et contrôle du conteneur/URL Supabase exacts, pas de proxy, Vercel désactivé sur cette branche.

## Test d'intégration isolé

1. Les 13 tests précédents de validation avec GoTrue/JWT.
2. Les 9 essais de correction des notes fictives et d'approbation de la révision 2.
3. Refus de publier sans mandat ou sans fichier PDF, création du PDF privé de l'élève fictif A3, transition \`publication_executed\`.
4. Lecture autorisée par l'élève A3 et son parent actuel ; refus aux autres élèves, administrateurs et enseignants, aux comptes étrangers et sans JWT.
5. Téléchargement réel via passerelle locale ; contrôle de l'empreinte et de l'absence de mise en cache.
6. Suppression temporaire de la liaison \`parent_links\`, suspension de l'inscription scolaire : **refus immédiat sur le même JWT**.
7. Retrait motivé : nouvelles lectures refusées, historique et stockage préservés ; blocage d'une deuxième publication.
8. Retrait du mandat du responsable : même l'ancien rejeu ne lui est plus permis.

## Portes de mise en production restant fermées

- Les PDF générés portent **« SPÉCIMEN / NON SIGNÉ / NON PUBLIÉ »** : l'état \`published\` testé en Docker **n'est pas un bulletin administratif réel**.
- Le circuit PDF/stockage/diffusion décrit ici ne constitue pas encore une architecture de production (proxy privé sécurisé à déployer, politiques de durée et de conservation, sécurité de signature/visas, évaluation réglementaire et conformité, suivi d'accès après transfert d'élève, gestion d'une réédition après retrait, audit de téléchargement, filigrane officiel, notifications).
- Le serveur de téléchargement n'est **pas déployé** et aucun écran parent/élève SCHOOLNET public n'est modifié. La recette visuelle Windows/mobile et l'accès utilisateur sur le vrai site ne sont pas autorisés.
- Aucun SQL sur Supabase principal ; aucune migration \`supabase/migrations\` de S4-D.7 ; aucune fusion \`main\`, aucun Vercel. PR #74 matières locales et PR #75 présences restent distinctes. Sauvegardes R2 en pause comme demandé.

**Critère de sortie de cette tranche** : CI réelle isolée (JWT/Storage/retrait) réussie, sans confondre le laboratoire avec une publication scolaire nationale. Les prochaines décisions concernent la conformité du modèle officiel, les délégations et l'architecture de production, pas un lancement automatique.
