# SCHOOLNET V8 — S4-D.8 / Interfaces Parent, Apprenant et Établissement pour les bulletins V2

**30 novembre 2026 — essai fonctionnel sur Supabase Docker fictif uniquement, pas une activation scolaire.**

## Portée et conservation des modules existants

La PR s'empile sur **#81**, qui valide techniquement la publication PDF privée, la lecture JWT élève/parent et le retrait. Le moteur de bulletin et les pages V1 ne sont **pas remplacés**. Aucun changement du Supabase principal, de la branche \`main\`, de Vercel ou des bulletins historiques.

### Trois parcours d'interface

**1. Responsable d'établissement — page locale \`/app/school/approval-lab?schoolnet_s4d3l_lab=1\`.** Le circuit existant (soumettre, décider, corriger, autoriser) est conservé. Le panneau S4-D.8 lit \`schoolnet_v8_s4d8_admin_controls\` sous JWT pour afficher les **habilitations réellement actives**, l'état du PDF, la révision et les autorisations de publier/retirer. Le bouton \`Préparer le PDF privé\` passe uniquement par une passerelle Node locale avec nouvelle vérification de compte GoTrue + mandat \`execute_publication\`. La publication demande une confirmation explicite ; le retrait demande un motif de 5 à 2000 caractères ET une confirmation explicite. Les écritures utilisent uniquement la RPC \`schoolnet_v8_s4d7_publication_transition\`, et l'UI relit PostgreSQL après la réponse.

**2. Parent/tuteur — \`/app/parent/bulletins-v2-lab?schoolnet_s4d3l_lab=1\`.** La liste ne contient que les bulletins de ses enfants **actuellement liés par \`parent_links\`** et réellement publiés. Aucune relation \`child_ids\` n'ouvre de droit. Chaque téléchargement déclenche une vérification JWT, l'autorisation serveur S4-D.7 et le hash SHA-256 du PDF reçu. Les bulletins retirés disparaissent à l'actualisation.

**3. Apprenant — \`/app/student/bulletins-v2-lab?schoolnet_s4d3l_lab=1\`.** La liste ne présente que ses propres bulletins V2 publiés, avec contrôle d'inscription scolaire active et aucune possibilité de consulter les documents d'un camarade.

### Sécurité et présentation

- Les trois routes sont sous le \`RoleGate\` existant. Les deux routes famille ont un second garde **Vite DEV + \`VITE_SCHOOLNET_S4D3L_LAB=1\` + navigateur localhost + URL Supabase exacte \`http://127.0.0.1:55421\` + paramètre URL explicite**. Sans ces verrous, retour aux bulletins V1.
- Liens vers les écrans V2 visibles dans les écrans V1 **uniquement** sur le laboratoire fictif. Pas de changement de menu en production.
- SQL local \`tests/s4d3p/disposable-ui-read-models.sql\` : \`schoolnet_v8_s4d8_my_documents\` et \`schoolnet_v8_s4d8_admin_controls\`, JWT \`auth.uid()\`, relation familiale \`parent_links\`, état publié et non retiré, affiliation scolaire active, mandats scolaires valides. Les résultats exposent **des métadonnées minimales**, jamais les chemins Storage.
- La passerelle serveur \`127.0.0.1:55977\` accepte désormais le navigateur de laboratoire en **CORS restreint** aux seules origines \`http://localhost:5174\` et \`http://127.0.0.1:5174\`. Aucun \`Access-Control-Allow-Origin: *\`. Téléchargements privés en \`Cache-Control: no-store\`; aucune URL publique ou signée ; clé \`service_role\` **jamais intégrée à Vite**.
- L'interface valide les octets du PDF et leur SHA-256, affiche un badge **SPÉCIMEN · NON OFFICIEL**, distingue les statuts et reste responsive. Le fichier enregistré par l'utilisateur n'est plus techniquement révocable une fois sur son disque : le retrait bloque les **nouveaux téléchargements**, pas les copies locales.
- Aucune création de \`supabase/migrations\`, aucun changement des tables ou RLS du Supabase principal.

### Tests CI

1. Contrats statiques des rôles, filtres SQL, JWT, CORS, notifications, absence d'URLs signées, garde local, lint et build Vite/TypeScript.
2. Supabase **Docker jetable** : suite S4-D.3l (13 tests), S4-D.5 (9 tests), S4-D.7 (11 tests), puis scénario S4-D.8 : liste vide après retrait de l'enfant A3, impossibilité de publier sans PDF, préparation PDF A1 par un responsable habilité, publication A1, lecture seulement par élève A1, ajout d'un lien parent->A1 puis lecture parent, refus aux étrangers, révocation instantanée du lien, suspension scolaire, retrait avec motif et disappearance des listes famille. Passerelle CORS restreinte testée par requêtes HTTP avec en-tête \`Origin\`.
3. Suppression des conteneurs et fichiers de laboratoire après CI.

### Limites de livraison et prochains points

- **Recette visuelle PC/mobile encore à réaliser**, même si les tests HTTP/JWT et la compilation sont verts.
- Les PDF sont encore marqués \`SPECIMEN / NON SIGNE / NON PUBLIE\`. La publication \`published\` n'est vraie que sur la **base fictive jetable**, sans homologation de bulletin officiel.
- Définition des mentions réglementaires, signatures, appréciations et réédition après retrait, gouvernance des délégations d'établissement, disponibilité et supervision d'une passerelle de production, traitement des transferts et accès historiques devront être validés avant tout GO SQL/main/Vercel.
- Les PR #74 et #75 restent indépendantes ; les sauvegardes R2 demeurent en pause conformément à la demande.

**Aucune commande ni secret requis de l'utilisateur pour la validation CI.** Une éventuelle démonstration locale Windows nécessitera ensuite un accord de recette séparé.
