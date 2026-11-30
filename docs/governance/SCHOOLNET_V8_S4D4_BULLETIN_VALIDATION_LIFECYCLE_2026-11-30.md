# SCHOOLNET V8 — S4-D.4 / Contrat métier de validation et de diffusion des bulletins V2

**Établi le 30 novembre 2026 — CADRAGE / RÉCONCILIATION, PAS ACTIVATION.**

**Statut de référence :** les sept orientations produit **D1=A à D7=A** ont déjà été explicitement validées le **27 novembre 2026**, dans la PR [#70](https://github.com/ramon77777/schoolnet/pull/70). Le présent document **ne les ré-arbitre pas**. En revanche, les mentions et les signataires applicables à chaque établissement/cycle, les délégations nominatives et les règles de classement restent **à confirmer** avant le développement de l'émission réelle.

**Périmètre technique inchangé :** PR #77 (maquette fictive) et PR #76 (préparation agrégée) restent draft. PR #74 (matières locales) et PR #75 (présences) restent indépendantes. Aucune migration SQL, aucune écriture de notes, aucune permission accordée, aucune publication, aucune fusion \`main\`, aucun déploiement Vercel. L'archive privée et son chantier R2 restent en pause.

> **Attention à la numérotation :** S4-D.4 désigne ici le **cadrage métier de la validation**, dans la suite conversationnelle de S4-D.3 (maquette). Le workflow directeur V8 utilise par ailleurs « D.4 » pour la **publication contrôlée réelle**. Ce document ne vaut **pas** livraison ou activation de cette publication.

## 1. Réutiliser l'existant plutôt que construire un doublon

| Source | Preuve / réutilisation |
|---|---|
| [PR #70](https://github.com/ramon77777/schoolnet/pull/70) — décisions D1–D7 | Référence produit **7/7 validée**, aucune politique installée chez les écoles |
| [PR #71](https://github.com/ramon77777/schoolnet/pull/71) — architecture des mandats, snapshots, cas et audit | Contrat serveur et tables privées **proposées** ; aucune migration principale |
| [PR #72](https://github.com/ramon77777/schoolnet/pull/72) — PostgreSQL / Auth JWT jetable | Laboratoire avec vrais comptes fictifs et contrôle JWT/PostgREST ; **pas** de backend principal |
| [PR #73](https://github.com/ramon77777/schoolnet/pull/73) — interface laboratoire | Réutiliser les opérations d'examen et l'historique ; ne pas reconstituer de second workflow |
| [PR #76](https://github.com/ramon77777/schoolnet/pull/76) — préparation agrégée | Page réelle en lecture seule ; RPC de synthèse **non installée** |
| [PR #77](https://github.com/ramon77777/schoolnet/pull/77) — maquette | Design fictif complet / incomplet **validé sur ordinateur**, non homologué et sans données réelles |
| V1 \`public.report_cards\` et anciennes RPC de bulletin | Préserver le fonctionnement historique ; **ne pas** recycler leurs autorisations pour V2 |

La conception doit ensuite consolider les composants utiles dans une branche de livraison dédiée et auditer leurs dépendances, **sans fusionner aveuglément les anciennes branches**.

## 2. Rôles, fonctions et séparation des responsabilités

Le rôle technique existant ne confère **aucune** permission automatique de validation, de signature ou de publication.

| Acteur / fonction | Peut faire dans le circuit V2 cible | Ne peut pas faire implicitement |
|---|---|---|
| Enseignant affecté à une matière (\`teacher\`) | Saisir/corriger ses notes dans son propre circuit pédagogique ; renseigner **sa propre appréciation de discipline** selon le périmètre et les règles en vigueur | Soumettre, approuver ou publier un bulletin administratif par sa seule qualité d'enseignant |
| Professeur principal **désigné** (fonction métier, pas nouveau rôle technique) | Coordonner le contrôle pédagogique et, selon mandat et politique, renseigner l'appréciation générale | Se substituer aux appréciations individuelles d'autres enseignants ; approuver seul sans habilitation |
| Responsable d'établissement (\`school_admin\`) avec capability \`submit\` | Préparer le dossier, contrôler les pièces, figer les données et soumettre à examen (D1=A) | Approuver **sa propre** soumission |
| Responsable mandaté \`school_admin\` avec capability \`decide\` | Demander une correction motivée, refuser ou approuver la **version figée** (D2=A), sous réserve qu'il soit différent du demandeur | Publier de plein droit ou approuver une version modifiée après examen |
| Diffuseur \`school_admin\` avec capabilities distinctes \`authorize_publication\` et \`execute_publication\` | Autoriser puis déclencher, séparément, l'émission effective (D3=A) ; l'approbateur peut cumuler ces capabilities **si elles sont accordées séparément** | Faire apparaître un bulletin à la famille dès l'approbation ; se donner lui-même un mandat |
| Responsable habilité \`withdraw\` | Retirer avec motif et audit un document réellement publié (D6=A) | Effacer l'historique ou masquer silencieusement une version antérieure |
| Chef d'établissement / direction reconnue (fonction métier) | Désigner, faire vérifier les mandats, confirmer les politiques et visas applicables (D4/D5) | Être considéré comme signataire effectif au seul motif qu'un compte \`school_admin\` existe |
| Super administrateur de plateforme (\`admin\`) | Assistance technique et initialisation **vérifiée** d'un mandat approuvé | Exercer un pouvoir pédagogique, approuver ou publier sans délégation scolaire distincte |
| Élève (\`student\`) / Parent-tuteur (\`parent\`) | Consulter **après \`publication_executed\`** le bon document, avec lien de filiation actif et contrôle serveur (D7=A) | Consulter les brouillons, un autre enfant, un bulletin retiré ou un autre établissement |

Une école ayant un seul compte administratif ne reçoit **aucune exception d'auto-approbation** : la soumission reste en attente d'un second mandat vérifié. La mise en place du responsable initial des délégations doit être formalisée.

## 3. Cycle de vie cible : actions et événements distincts

Les libellés ci-dessous reprennent le contrat historique S4-D.3j/3k ; la publication effective et son stockage restent à réaliser.

\`\`\`mermaid
flowchart TD
 A["Précontrôle du programme et des moyennes V2"] --> B{"Complet et mentions requises présentes ?"}
 B -- "Non" --> C["Incomplet / non configuré : émission bloquée"]
 B -- "Oui" --> D["Instantané immuable + dossier brouillon"]
 D --> E["review_submitted : soumission par mandat submit"]
 E --> F{"Décision d'un autre responsable mandaté"}
 F -- "Correction motivée" --> G["correction_requested : nouveau snapshot / nouvelle version"]
 F -- "Refus motivé" --> H["approval_refused : dossier refusé"]
 F -- "Approbation" --> I["approval_granted : approuvé"]
 G --> A
 H --> A
 I --> J["publication_authorized : capability dédiée"]
 J --> K{"Artefact privé produit, contrôlé et version identique ?"}
 K -- "Non" --> L["Émission refusée / à réessayer : pas de statut publié"]
 K -- "Oui" --> M["publication_executed : publié"]
 M --> N["Accès élève / parent lié, au serveur"]
 M --> O["publication_revoked : retrait motivé, traçable"]
 O --> P["Accès en ligne coupé, historique conservé"]
\`\`\`

**Invariants incontournables :**

1. \`précontrôle complet\` ≠ \`review_submitted\` ≠ \`approval_granted\` ≠ \`publication_authorized\` ≠ \`publication_executed\`.
2. La décision est attachée à **une version immuable** : établissement, année, classe, période, élève, matières, coefficients, notes effectivement publiées, dispenses, mentions de la politique et empreinte des sources.
3. Une correction de note, matière, coefficient, appréciation déclarée obligatoire ou politique applicable après gel invalide la décision antérieure : **nouvelle version et nouvel examen**. Aucune modification silencieuse du PDF déjà publié.
4. Chaque opération doit revérifier en **PostgreSQL** l'identité issue de \`auth.uid()\`, l'affiliation active, la délégation, l'école, la classe, l'année, la période, l'élève et la version. Aucun pouvoir ne vient d'un \`role\`/ \`actorId\` fourni par le navigateur.
5. Journal **append-only** : événement, auteur, capability, identifiants de portée, version, motif quand nécessaire, horodatage serveur, clé d'idempotence et version précédente.
6. Actions atomiques, rejet des décisions concurrentes, prévention des doubles clics et clés rejouées. Aucune publication si le fichier n'est pas réellement généré et référencé dans un stockage **privé**.
7. Un retrait coupe les **futures consultations en ligne** ; SCHOOLNET ne peut pas supprimer un PDF déjà téléchargé par le destinataire. Prévoir une version de remplacement / obsolescence vérifiable.

## 4. Mentions du futur bulletin — distinguer base produit et obligations à vérifier

Le cahier des charges initial SCHOOLNET est généraliste ; il ne fournit **pas** un modèle national de bulletin secondaire homologué. La maquette S4-D.3 ne doit pas être confondue avec un tel modèle.

| Zone du document | Socle de données produit (exiger une source authentique) | Politique officielle / locale encore à confirmer |
|---|---|---|
| En-tête | Identité de l'établissement, année scolaire, cycle/niveau, classe et période | Autorité de tutelle, identification réglementaire, logo, localisation, coordonnées, numéro et présentation officielle |
| Élève | Identité scolaire et matricule, lien actif au bon établissement/classe pour la période | État civil ou autres mentions de gestion exigibles pour le cycle ; minimisation des données personnelles |
| Résultats | **Liste exacte** des matières attendues par programme approuvé, coefficient approuvé, moyenne réellement calculable, total de points et moyenne générale selon règles validées | Présentation des évaluations, rang par discipline, comparateurs de classe, conduite, matières facultatives, dispenses |
| Assiduité et conduite | Valeurs datées issues des modules autorisés, jamais inventées | Heures d'absence justifiées/non justifiées, note de conduite et coefficient, selon textes applicables à l'année/cycle |
| Appréciations | Texte attribué à l'enseignant de la matière et éventuellement au professeur principal désigné | Présence obligatoire, visa individuel et modalités d'attestation, selon établissement/cycle |
| Conseil de classe | Décision **effective et enregistrée** par autorité compétente, si applicable à la période | Mentions d'orientation/passage/redoublement, distinctions, sanctions : uniquement sur décision réelle, notamment en fin d'année |
| Visa, signature et version | Identité de la personne habilitée, date de visa, version figée, état de publication et identifiant de document **uniquement après émission** | Signature/cachet du chef d'établissement, visas enseignants et professeur principal, reconnaissance juridique éventuelle de signature électronique |

**Règle D5=A :** la plateforme proposera un schéma de champs commun, mais une politique **versionnée par établissement et cycle** doit déclarer quels champs sont effectivement obligatoires selon les exigences applicables. Si l'un de ces champs obligatoires n'est pas alimenté par une source autorisée, **l'émission et la publication sont bloquées**. Aucun faux nom, note, absence, rang, décision, visa, signature ou cachet.

### Ancrage documentaire ivoirien — indicatif, conformité à confirmer

Des supports pédagogiques de la **Direction de la Pédagogie et de la Formation Continue (DPFC)** décrivent le bulletin comme liaison entre école et parents, mentionnent classe, identité, période, résultats, rangs, appréciations et visa du chef d'établissement ; un support 2024 évoque les signatures des professeurs et du chef d'établissement. Ce sont des **supports de formation**, **pas une validation exhaustive d'un modèle réglementaire en vigueur pour 2026–2027 ou pour tous les cycles**.

Références à examiner pour le pilote :
- https://dpfc-ci.net/wp-content/uploads/dpfc_fichiers/2019-2020/psgouv2019/Modules%20du%20secondaire_Contractuels%202019/Modules%20contractuels_Anglais/Modules%20transversaux%20Formation%20_Anglais.pdf
- https://dpfc-ci.net/modules_dpfc/modules_2024/secondaire/Physique-Chimie%20-%20Module%20de%20formation%202024.pdf
- https://dpfc-ci.net/textes-officiels-2-3-2/ (textes de référence, dont les circulaires sur coefficients et conduite)

**À vérifier avant toute activation** : année scolaire concernée, niveau/cycle, caractère obligatoire des rubriques, décision du conseil de classe, signature et cachet, traitement de la note de conduite, coefficients et régime des dispenses. Ne jamais transformer un exemple d'un ancien bulletin en règle nationale codée en dur.

## 5. Calcul, rang et arrondi : garde-fous

- **Moyenne matière** : calculer au serveur à partir des évaluations publiées et de leurs coefficients autorisés. Une note publiée \`0\` est une vraie valeur ; \`NULL\` reste une absence de donnée, jamais un zéro de remplacement.
- **Moyenne générale** : calculer côté PostgreSQL avec les **matières officiellement attendues**, coefficients approuvés et politique de complétude valide ; aucune moyenne publiée sur un programme incomplet.
- **Précision** : \`NUMERIC\` et précision intermédiaire conservée ; afficher les moyennes au format requis (actuellement deux décimales dans le contrat) **sans arrondis cumulés** ; approuver la règle exacte d'arrondi avant classement/décision.
- **Classement** : **non activé** tant qu'une politique de cohorte comparable (classe/année/période, transferts, dispenses, moyennes incomplètes), d'ex æquo et de rang par matière/général n'est pas formellement confirmée. Ne pas attribuer de rang fictif et ne pas trier des moyennes provisoires comme des résultats officiels.
- **Décision d'orientation** : ne jamais déduire automatiquement « admis », « redouble », « exclu » d'un seuil de moyenne ; enregistrer uniquement la décision compétente, applicable à la période et au cycle.

## 6. Politique de signatures / visas (à valider par établissement)

- **Appréciation de discipline** : auteur enseignant affecté à la discipline, selon les règles pédagogiques ; une correction reste tracée et réattribuée à son auteur.
- **Appréciation générale** : professeur principal désigné ou acteur pédagogique expressément mandaté ; l'absence de désignation ne doit pas produire un faux texte de synthèse.
- **Visa de direction** : attestation par la personne mandatée et identifiée ; pas de signature ou cachet fictif/automatique.
- **Accusé de réception parent/tuteur** : **étape après publication**, si exigée par la politique locale ; ne doit pas être simulée comme signature d'approbation scolaire.
- **Signature électronique** : une authentification et un clic applicatif prouvent un événement interne, mais **ne suffisent pas à affirmer qu'une signature électronique remplit toutes les exigences juridiques**. La valeur probante, la forme et le stockage des preuves devront être vérifiés et approuvés avant d'en faire une mention officielle.

## 7. Cas de recette / critères de non-régression

| Cas | Sortie exigée |
|---|---|
| Programme de 6e A incomplet, coefficient manquant, évaluation non publiée | Préparation **incomplète** ; aucune soumission ni moyenne générale inventée |
| Note publiée \`0,00/20\` et tous les autres résultats complets | Zéro conservé, moyenne calculée conformément à la politique |
| Enseignant tente d'approuver ou admin technique tente de publier | Refus serveur, pas d'événement de décision |
| Demandeur = approbateur ou deuxième acteur non désigné | Approbation refusée ; aucune exception implicite |
| Responsable de l'école A lit/agit sur école B | Refus complet, sans noms, notes ni existence de cas |
| Mandat expiré ou révoqué entre affichage et clic | Refus à la transition, contrôle temps serveur |
| Note, coefficient, appréciation obligatoire ou politique change après snapshot | Version obsolète ; nouvel instantané et nouvel examen |
| Deux clics sur « Approuver », concurrence, clé d'idempotence rejouée | Au plus une décision valide, audit cohérent |
| Approbation accordée sans permission de diffusion | Bulletin **non publié** et invisible à la famille |
| Erreur Storage/PDF durant émission | Pas d'événement \`publication_executed\`, état non publié |
| Parent sans lien actif, ancien tuteur, élève d'une autre école | Refus d'accès serveur, pas de lien public |
| Publication retirée après téléchargement | Lien SCHOOLNET coupé, audit/version conservés, statut historique clair ; ne pas promettre l'effacement local |

## 8. Feuille de route ciblée, sans rouvrir les lots validés

1. **Actuel S4-D.4 (ce document)** : réconcilier D1–D7 validées avec maquette #77 et moteur de préparation #76 ; formaliser les zones du document et les cas de refus **sans nouveau développement SQL**.
2. **Prochaine validation métier limitée** : établir pour l'établissement pilote et son cycle la liste effective de champs exigibles, l'attribution des responsables, les règles d'arrondi/rang, les visas, les décisions de conseil et les sources légales à jour. Ne pas répéter un vote D1–D7.
3. **Consolidation du code existant** #67–#73 seulement après cette validation : identifier le minimum utile, garder les tests Auth/JWT sur laboratoire jetable, ne pas réimplémenter une deuxième machine à états.
4. **Activation séparée et ultérieure** : contrats SQL, publication PDF privée, droits des familles, retrait, essais A/B / JWT / traçabilité puis GO SQL, GO fusion et GO Vercel distincts. Ces autorisations **ne sont pas données** ici.

## 9. État de clôture de la présente tranche

- **Acquis :** D1–D7 validées au niveau produit (PR #70), maquette fictive V2 reçue/validée sur ordinateur (PR #77), règles essentielles de séparation des pouvoirs, correction et accès famille explicitées dans les anciens contrats.
- **Restant :** validation documentaire du modèle de bulletin 2026–2027 par cycle/établissement, mandats nominatifs, politiques de rang/arrondi, signatures, gouvernance de diffusion et activation technique.
- **Aucun changement technique exécuté** dans ce cadrage : ni code des notes, ni données scolaires, ni SQL principal, ni main, ni Vercel, ni réouverture de R2.
