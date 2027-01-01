# SCHOOLNET Général — préparation de la classe pilote réelle

État au 1er janvier 2027 : classe et cours préparés en production. Le propriétaire a choisi la **6e**, une capacité initiale de **trois nouveaux apprenants** et **Yapi Bernard**. Le Français proposé est retenu pour cette préparation. Aucune première séance réelle n’a encore eu lieu.

## Configuration effective

| Élément | État |
| --- | --- |
| Classe libre | **6e A**, année **2026-2027**, capacité **3**, effectif **0** |
| Identifiant de classe | `9cd933a3-4cab-496c-95cb-b59e19fddc59` |
| Enseignant | **Yapi Bernard**, compte enseignant confirmé et non bloqué |
| Matière centrale | **Français**, catalogue existant réutilisé |
| Cours | **Français — Compréhension de l’écrit — Pilote 6e** |
| Identifiant du cours | `562add78-b4a5-4ce8-b0e9-c4b999bae415` |
| Support | **Séance 1 — Un livre retrouvé (à relire)**, masqué dans le cours |
| Quiz | **Comprendre un récit court — Séance 1**, 5 questions à choix unique, sur 5, brouillon, sans échéance |
| Identifiant du quiz | `b7e9c4c2-228d-4238-a11b-758d01671fb2` |
| Calendrier et vidéo | Aucun créneau, aucune séance ni salle vidéo créés |
| Admission et facturation | Aucune admission, inscription, affectation d’apprenant ou souscription créée |

La classe **6e A** du Collège Test Code Auto reste distincte : son identifiant et son contexte scolaire ne sont pas ceux de cette classe libre. Ne pas rechercher une classe uniquement par son nom.

## Accès par les outils existants

Le Super Administrateur retrouve la classe dans **Administration → Classes**, bloc SCHOOLNET Général, puis l’affectation pédagogique de Yapi Bernard. Dans **Contenus**, rechercher le titre du cours et ouvrir sa gestion pour consulter le support. Le bouton **Rendre visible / Masquer** modifie seulement la visibilité de la ressource choisie après confirmation. Le contenu est conservé et les accès au cours restent contrôlés par les règles existantes.

Yapi Bernard retrouve le cours dans **Mes cours** et le quiz dans **Évaluations**. Le brouillon a été préparé par le Super Administrateur ; il reste à relire et à adapter par l’enseignant avant publication. L’enseignant peut ouvrir le support masqué dans la gestion de son cours. Le Super Administrateur pourra le rendre visible après cette relecture.

La [fiche de lecture](https://schoolnet-snowy.vercel.app/pilote/francais-6e-comprendre-un-recit.html) est un document pédagogique général, original, imprimable, sans donnée personnelle ni corrigé. Son URL est publique ; le masquage concerne sa présentation dans le cours et ne rend pas cette page confidentielle. Les réponses du quiz sont conservées dans l’outil d’évaluation, en brouillon.

## Première séance proposée — 30 minutes

| Durée indicative | Activité | Preuve à relever lors du pilote |
| --- | --- | --- |
| 0–5 min | Connexion, accès au cours, vérification du son et des consignes | Chaque participant ouvre son propre compte et le bon cours |
| 5–10 min | Lecture du récit « Un livre retrouvé » | Le support s’ouvre sur le téléphone ou l’ordinateur de chaque apprenant |
| 10–17 min | Personnages, indices du texte et justification orale | Chaque apprenant formule au moins une réponse |
| 17–23 min | Quiz de compréhension, après publication par l’enseignant | Tentative et remise visibles dans les outils existants |
| 23–28 min | Retour collectif, puis traitement des résultats par l’enseignant | Résultat publié et lisible par l’apprenant ; parent limité à son enfant |
| 28–30 min | Bilan des accès et du déroulement | Difficultés et corrections consignées avant extension du pilote |

Les durées sont des propositions, sans réservation de calendrier. Un horaire réel sera fixé avec l’enseignant et les familles. Le sujet permet d’évaluer les usages de la plateforme ; il ne constitue pas une évaluation scolaire officielle.

## Parcours restant à réaliser avec les participants

| Parcours | Préparation / résultat attendu | Statut |
| --- | --- | --- |
| Nouvelles admissions | Identifier jusqu’à trois nouveaux apprenants et leurs responsables ; vérifier les autorisations et coordonnées ; utiliser le circuit existant pour de nouvelles demandes | Participants à fournir ; aucune demande actuelle finalisée |
| Activation | Chaque nouvel utilisateur active lui-même son accès ; l’apprenant sans e-mail suit le circuit déjà disponible | À réaliser après admission autorisée |
| Rattachement parent | Vérifier l’identité du responsable et le lien avec son enfant, avec ses propres identifiants | À réaliser, aucun lien actuel modifié |
| Enseignant | Yapi Bernard se connecte, relit le support et adapte le quiz ; les droits SQL sont vérifiés, sa connexion personnelle n’a pas été testée pendant cette préparation | Relecture et connexion réelle à faire |
| Apprenant | Accéder au bon cours, au support rendu visible et au quiz publié ; remettre une réponse | À réaliser sur les nouveaux comptes autorisés |
| Parent | Consulter le suivi et les résultats publiés de son enfant ; vérifier l’absence d’accès à un autre enfant | À réaliser sur un rattachement autorisé |
| Vidéo | Choisir un horaire, créer la séance avec le service existant et tester plusieurs participants | Séance réelle à organiser ; aucune salle ouverte |
| Retrait d’accès | Définir un accès temporaire explicitement autorisé et vérifier sa révocation après la recette | À organiser sans toucher aux dossiers existants |

Ne pas utiliser ni finaliser une ancienne demande pour compléter artificiellement l’effectif. Ne pas déplacer un apprenant déjà inscrit. Ne pas attribuer un parent fictif à un compte réel. Aucun mot de passe n’est partagé ni inscrit dans cette fiche.

## Repères pour la relecture pédagogique

Le récit et les questions sont dans `content/schoolnet-pilot-6e-sg11.json`. Réponses attendues : avant les cours mercredi ; la carte portant le nom de Moussa ; le livre à rendre le jour même ; « il » désigne Moussa ; vérifier ses affaires avant de partir. Les questions peuvent être adaptées dans l’éditeur existant. Conserver le statut **Brouillon** jusqu’à la validation de l’enseignant et au choix du moment de passation.

## Vérifications de préparation

La même préparation a d’abord été exécutée puis intégralement annulée dans une transaction, sans envoi externe. Les **38 contrôles** ont réussi avant l’installation, puis lors de l’installation atomique. Ils couvrent les prérequis, les outils d’affectation existants, le contenu préparé, les droits SQL de l’enseignant choisi et l’absence d’accès pour un autre enseignant.

Un contrôle avant/après sur **22 tables** vérifie que chaque ligne antérieure est conservée à l’identique et que seules les créations prévues sont présentes. Les trois inscriptions, leurs cinq événements, les affectations d’apprenants, demandes d’inscription, profils, liens familiaux, remises, notifications, créneaux et séances existants sont inchangés. Ces contrôles techniques ne remplacent pas la recette avec les personnes réelles.

Six contrôles de visibilité ont été exécutés puis annulés : publication et masquage ciblés, rejet d’une vue périmée ou d’un mauvais cours, absence de modification et de lecture par un enseignant non affecté. Les neuf comptes apprenant et parent actuels n’ont aucun accès au cours, au support dans le cours ou au quiz pilote, vérifié en lecture seule. Dix-neuf tests de régression réussissent ; compilation réussie et lint sans erreur, avec douze avertissements préexistants.

Le script `supabase/seeds/sg11_pilot_preparation.sql` est conservé avec une annulation finale par défaut et refuse de créer une seconde classe pilote. **Ne pas le rejouer après installation.** Utiliser `supabase/verification/sg11_pilot_readonly.sql` pour l’état courant.

L’ouverture générale reste soumise aux autres éléments de `schoolnet-general-opening.md`, notamment les contacts opérationnels et la récupération vérifiée. La validation métier des modalités SG-10 est enregistrée ; elle ne déclenche ni prélèvement, ni remboursement, ni suppression de données.
