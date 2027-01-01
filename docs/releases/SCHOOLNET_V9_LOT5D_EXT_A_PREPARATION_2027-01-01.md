# SCHOOLNET V9 — 5.D-EXT-A : préparation annuelle multi-périmètre

## Objectif et limites

Le calendrier `school_years.is_current` reste global (unicité). Une
bascule locale ne doit donc jamais modifier ce drapeau. Le moteur ancien
est préservé pour le registre historique, mais l'interface de préparation
normale est désormais en simulation quand le catalogue contient aussi
des établissements ou des groupes libres. Le Super Administrateur peut
consulter le plan de l'année suivante indépendamment d'une reprise
historique encore à rapprocher.

**Pas de changement de calendrier ni de dossiers.** Les choix restent
en mémoire React, non enregistrés. L'interface centrale existante
`AdminYearRollover` réutilise son catalogue d'inscriptions et de niveaux ;
seules les capacités SG et les libellés d'école nécessaires sont lus en
plus. Un plan structurel complet n'est jamais une autorisation d'écriture.

## Règles conservatrices de PREPARATION

- Une seule année courante, prochaine année immédiate et non chevauchante.
- Dossier source actif ; aucune décision par défaut. Choix explicite :
  passage au niveau suivant du catalogue, redoublement au même niveau,
  départ/non-réinscription sans classe. Le catalogue n'est pas une décision
  pédagogique ou réglementaire ; ne pas déduire une promotion des notes.
- Destination dans la même école, ou le même contexte libre/historique,
  en année cible. Aucune conversion de contexte ou changement d'école
  implicite. Pas de création automatique de classe.
- Les brouillons source, dossiers cibles (tout statut), actifs hors
  année, affectations cibles ou affiliations officielles incohérentes
  nécessitent un rapprochement préalable.
- Capacité SG : agrégat des décisions par classe cible, refus de dépasser
  la capacité paramétrée, pas de capacité inventée pour les établissements.
- SQL candidat privé `review_lot5d_scoped_annual` : vérifie également
  l'affiliation/affectation officielle source, le roster et les conflits.
  STABLE/SECURITY INVOKER, aucun grant aux rôles API, base jetable
  `schoolnet_lot5d_ci` obligatoire, uniquement un résultat structurel.
  Pas de DDL dans migrations, pas d'appel depuis le client.
- Ne pas réutiliser l'intention `sg_admission_intents` comme pseudo-demande
  pour une réinscription annuelle. Son usage en test est uniquement
  la création initiale d'une inscription fictive avec les gardes réelles.

## Recette

24 tests Node nouveaux : séparation des périmètres, choix, capacité,
corruption du registre, absence d'écriture et intégration côté page.
Régression 1 215/1 215 tests locaux ; lint sans erreur (12 avertissements
préexistants). Le workflow existant réutilise les fixtures PostgreSQL et
les garde-fous SG-2/SG-3 pour vérifier le candidat SQL, sans secret ni DB
hébergée. Qualification réussie : **4/4 jobs CI**, dont les dix contrôles
SQL EXT-01 à EXT-10 et la requalification du circuit historique/Auth/Storage.
[Run GitHub 53185730961](https://github.com/ramon77777/schoolnet/actions/runs/53185730961).
Commit applicatif `f51bbae470fae3fd50a96adcdbe0069a3329af1d`,
déploiement Vercel constaté READY (production, même SHA). Vérification
production avant/après en lecture seule : empreintes des inscriptions,
événements, affectations, année active, périmètre et ACL R2.5 identiques.
Fonction de revue annuelle absente de production ; aucune migration appliquée.
**EXT-A validé pour la préparation en lecture seule**, non pour une bascule.
Pas de recette visuelle authentifiée du nouveau panneau dans ce cycle.

## Décisions nécessaires au sous-lot EXT-B

Préparer un circuit de décisions réellement enregistrées et vérifiées,
distinct de la simulation : le responsable local propose/valide dans
son établissement ; le Super Administrateur coordonne les groupes libres
et le registre historique. Une réinscription libre doit reposer sur une
confirmation familiale vérifiée, non sur une nouvelle demande fictive.
Une bascule globale atomique ne peut être autorisée qu'après traitement
de tous les périmètres, validité des mandats, contrôles annuels et
sauvegarde/restauration. Les données historiques, comptes, liens familiaux,
justificatifs, évaluations, pièces administratives et finances ne sont
ni copiés ni modifiés implicitement. Les circuits R2.5 restent inchangés.
Ces règles d'exécution devront être confirmées avant d'implémenter
ou d'ouvrir les écritures.
