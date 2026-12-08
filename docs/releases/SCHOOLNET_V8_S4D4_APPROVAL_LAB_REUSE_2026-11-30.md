# SCHOOLNET V8 — S4-D.4 / Intégration du laboratoire de validation historique

**Statut : code candidat sur branche isolée, aucune activation sur SCHOOLNET principal.**

## Origine et logique

L'application réutilise le **moteur d'approbation déjà développé et testé** dans les PR #72 et #73 : comptes scolaires fictifs, PostgreSQL Supabase local jetable, JWT GoTrue réels, ouverture et soumission de dossier, décisions d'un deuxième responsable, autorisation distincte de diffusion et journal persistant. Le backend existant, les vérifications SQL et les tests `tests/s4d3l/real-ui-lab-http.mjs` sont repris. Aucune deuxième machine à états n'est créée.

## Route isolée

`/app/school/approval-lab?schoolnet_s4d3l_lab=1`, sous le rôle applicatif `school_admin`.

La route est **inaccessible** tant que les conditions suivantes ne sont pas simultanément vraies : Vite en mode DEV, `VITE_SCHOOLNET_S4D3L_LAB=1`, navigateur sur `localhost` ou `127.0.0.1`, variable `VITE_SUPABASE_URL` **exactement égale** à `http://127.0.0.1:55421`, paramètre URL d'activation et compte Auth `school_admin` non fictivement simulé (les **données de cet environnement** restent fictives).

La bibliothèque d'API répète ces contrôles à chaque action et les RPC vérifient côté PostgreSQL le JWT, la portée scolaire, la délégation et la version. Aucun code d'approbation du laboratoire n'est utilisé sur le Supabase principal. Le lien n'apparaît dans la maquette S4-D.3 que lorsque le véritable environnement **local jetable** est activé.

## Opérations fonctionnelles dans le laboratoire

Ouvrir un dossier depuis un élève fictif prêt ; soumettre ; déconnecter le compte demandeur ; se connecter avec un décideur distinct ; approuver/refuser/demander correction avec motif ; autoriser la publication ; relire l'état et l'historique persistés depuis PostgreSQL.

**Ne fonctionne pas et n'est pas annoncé comme tel :** génération du PDF, signature, `publication_executed`, Storage, visibilité élève/parent, retrait réel, émission de documents. La dernière transition possible est `authorized_for_publication`, **pas** `published`.

## Éléments réutilisés de la PR #73 (commit 56a48c1)

- `src/features/official-documents/lib/schoolBulletinLocalLabGuard.ts`
- `src/features/official-documents/lib/schoolBulletinLocalLabApi.ts`
- `src/features/official-documents/pages/SchoolBulletinLocalLab.tsx`
- `src/features/schools/lib/schoolOfficialGeneralAveragesApi.ts` et son modèle
- SQL de prévisualisation C3-C3 et S4-D.3b dans `supabase/proposals`, **non migré**
- SQL des six tables privées et des RPC de test dans `tests/s4d3k` et `tests/s4d3l`
- Fixtures/Auth GoTrue, configuration Supabase CLI et script d'installation **local vierge**.

Le script d'installation est conservé, sauf pour l'URL de la nouvelle route V8. Il vérifie le nom du conteneur Docker exact, refuse une base non vierge et écrit les identifiants fictifs exclusivement dans des fichiers `*.local` exclus par Git. **Ne transmettre aucune clé ni capture contenant ces identifiants dans le chat.**

## CI et critères

- `npm run qa:v8-s4d4-lab` : environnement local exact, refus URL hébergée, compte requis, rôle/gate, API et fonctions SQL originales, séparation demandeur/décideur, publications non implémentées, contrôle gitignore/Vercel.
- `npm run lint` + `npm run build`.
- Workflow de laboratoire Docker : Supabase CLI `2.122.1`, configuration dédiée (ports 55421/55422), comptes GoTrue fictifs, tests HTTP/JWT réels et suppression du conteneur en fin de test.

## Recette Windows ultérieure (pas nécessaire pour la CI)

Si le laboratoire doit être présenté, vérifier d'abord `git status -sb` puis récupérer la branche dans `D:\Bakary\10 autres\schoolnet-tests`. Ne pas écraser les modifications locales.

La recette complète de l'ancien laboratoire se trouve dans `docs/releases/SCHOOLNET_S4D3L_LOCAL_APPROVAL_UI_2026-11-27.md` sur la branche de la PR #73. Pour cette variante V8 : `npm run lab:s4d3l:setup`, `npm run dev -- --mode s4d3l --port 5174`, et ouvrir `http://localhost:5174/app/school/approval-lab?schoolnet_s4d3l_lab=1`. **Ces commandes ne doivent être exécutées que sur un laboratoire Docker Supabase neuf, identifié et isolé** ; jamais sur le projet Supabase hébergé ou des données scolaires.

La version ordinaire `localhost:5173` utilisant Supabase principal ne peut **pas** présenter la nouvelle interface d'approbation. Cette limitation est volontaire.

## Portes restantes

Les PR #74 et #75 sont distinctes ; les PR #76/#77 contiennent la préparation des bulletins et la maquette validée sur ordinateur. Cette branche est **empilée sur #77**. Aucun SQL ne change le Supabase principal ; aucun `main`, aucune mise en production, aucun rapport familial publié.

Avant activation scolaire, il reste à stabiliser la configuration des programmes/coefficients, les mandats réels d'établissement, le gel des snapshots, la politique de signatures, les règles officielles de bulletins, les cas de correction/reprise, la production PDF privée, l'autorisation et l'exécution distinctes de publication, l'accès familial et le retrait/audit. Les décisions métier D1–D7, déjà validées, ne sont pas rouvertes.
