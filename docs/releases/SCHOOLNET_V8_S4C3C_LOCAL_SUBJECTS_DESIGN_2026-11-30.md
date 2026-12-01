# SCHOOLNET V8 — S4-C.3-C — matières communes et matières propres aux établissements

**Décision métier validée le 30 novembre 2026.** Ce document spécifie l'évolution à intégrer à la PR #74, sans autorisation d'appliquer de SQL au Supabase principal, de fusionner `main`, de publier sur Vercel ou de modifier les matières existantes. **Statut : cadrage et audit en lecture seule ; correctif non encore livré.**

## 1. Décision fonctionnelle

- **Référentiel commun :** le Super Administrateur SCHOOLNET (`admin`) crée et administre les matières générales. Elles peuvent être choisies par les établissements mais ne sont jamais affectées automatiquement à une classe ou à un enseignant.
- **Catalogue local :** un administrateur d'établissement (`school_admin` avec affiliation active et non révoquée) peut enregistrer une matière utilisable uniquement dans l'établissement qu'il administre. Un établissement tiers ne doit ni voir, ni modifier, ni sélectionner cette matière.
- **Programme officiel :** l'administrateur d'établissement choisit explicitement, pour chaque école/classe/période, des matières communes ou locales, puis confirme la complétude avant approbation. Les affectations d'enseignants sont indépendantes et purement indicatives.
- **Coefficients, notes et bulletins :** continuer à utiliser les modules et permissions existants. Une matière absente de coefficient ou d'évaluations reste incomplète, sans fausse moyenne ; aucune publication automatique.
- **Nom/code :** doublons interdits au sein du même établissement et dans le référentiel global selon des règles normalisées ; une école peut avoir des matières distinctes portant un code affiché identique à celui d'une autre école. Afficher l'origine « SCHOOLNET » ou « Mon établissement ». Pas d'injection silencieuse des 15 matières du site public.

## 2. Constat vérifié sur le vrai schéma (lecture seule)

`public.academic_subjects` comporte actuellement `id` (UUID), `code` (TEXT, unique globalement), `name`, `is_active`, `sort_order`, `created_by`, `updated_by` et les horodatages. **Pas de `school_id` aujourd'hui.** Les politiques existantes sont `academic_subjects_admin_all` (`is_admin()`) et `academic_subjects_read_authenticated` (`SELECT USING true`). Il faut donc **remplacer la lecture globale ouverte** avant toute insertion de matière privée à un établissement.

Les références étrangères existantes pointent vers `academic_subjects.id` depuis `class_subject_settings`, `course_subjects`, `schoolnet_private.school_course_links`, `schoolnet_private.school_official_curriculum_subjects`, `schoolnet_private.school_period_subject_coefficients`, `schoolnet_private.school_teacher_coefficient_events`, `schoolnet_school_assignment_events` et `schoolnet_school_teacher_subject_assignments`. Une table parallèle de matières locales seule ne serait donc pas compatible sans refonte de ces liens.

Plusieurs fonctions, notamment `schoolnet_private.school_official_curriculum_manage`, `school_set_subject_coefficient`, `school_grading_configuration`, `school_course_catalog`, `local_school_assignment_catalog`, `teacher_set_subject_coefficient` et les calculs de moyennes, consomment les matières académiques. **Les RPC privilégiées doivent vérifier l'appartenance de chaque matière à l'établissement, pas simplement l'authentification.**

## 3. Architecture technique candidate — à valider par audit SQL isolé

Conserver l'**identifiant UUID de `public.academic_subjects` comme identifiant canonique** dans les FK et ajouter un champ nullable `school_id` vers l'établissement : `NULL` = commun SCHOOLNET, UUID = matière locale de cet établissement. Ceci évite de réécrire les liens existants vers les matières communes et permet aux fonctionnalités S4-B/S4-C d'utiliser la même clé.

- **Compatibilité :** toutes les matières existantes restent `school_id IS NULL`, avec ID, code, notes, coefficients et associations inchangés.
- **Unicité :** analyser et remplacer la contrainte `UNIQUE(code)` par une unicité sur codes normalisés commune d'une part et par couple école/code d'autre part, tout en testant les parcours dépendants d'une unicité globale.
- **RLS :** lecture autorisée des matières communes et des matières locales des écoles administrées/affiliées selon le rôle exact ; aucune lecture locale d'une autre école. Création locale réservée à un `school_admin` actif dans cette école. Seul `admin` peut créer/modifier les matières globales.
- **Immutabilité du propriétaire :** interdire au `school_admin` tout transfert `school_id` vers une autre école ou vers `NULL`. Archiver/désactiver avec contrôle des usages au lieu de supprimer physiquement une matière référencée.
- **Contrôle serveur :** dans chaque RPC qui accepte `subject_id`, refuser toute matière locale dont `school_id <> p_school_id` ; vérifier aussi classe/année/école et relation active. Tester les fonctions `SECURITY DEFINER` indépendamment du comportement RLS.
- **Respect V1 :** ne modifier ni le calcul des moyennes par matière déjà livré, ni les données de notes, ni les bulletins historiques ; le changement doit être additif et contrôlé.
- **Audit :** auteur, établissement, horodatage des créations/changements de statut ; aucune donnée nominative dans les logs de recette.

**Alternative à réévaluer lors de la revue SQL :** ne pas relâcher l'unicité globale des codes si des modules historiques l'exigent ; dans ce cas choisir des codes internes qualifiés et maintenir une représentation lisible du code local.

## 4. Interface et parcours attendus

Dans l'espace `school_admin`, ajouter « Matières de mon établissement » avec deux vues, **Matières communes disponibles** et **Matières de mon établissement**, recherche et états vides/erreur/chargement. Proposer ajout local avec code, libellé et confirmation ; aucune fonction de modification globale. Réutiliser les composants et la navigation existants.

Dans « Moyennes générales officielles » → « Définir les matières », proposer l'union des matières communes et locales autorisées pour l'établissement, même sans enseignant affecté. Afficher l'origine et l'état d'affectation. Bloquer l'approbation tant que l'administrateur n'a pas attesté l'exhaustivité, et signaler coefficient/évaluation manquants. Un changement de catalogue ne doit pas approuver silencieusement les programmes déjà enregistrés.

L'espace Super Administrateur `/app/admin/academic-subjects` reste dédié aux matières communes.

## 5. Portes obligatoires et recette

1. **G0 / audit :** inventorier contraintes, vues, RPC/SECURITY DEFINER, RLS, lecteurs V1/V2 et migrations existantes. Identifier les accès au catalogue par apprenant, enseignant et parent, sans élargir leurs droits scolaires.
2. **G1 / schéma proposé :** rédiger migration additive, préflight, postflight et plan de rollback ; tester les cas de doublons et dépendances dans une base jetable avec les versions PostgreSQL/extensions compatibles.
3. **G2 / isolation :** école A et école B ; même code local dans A et B ; refus B de consulter/créer/modifier/affecter la matière de A ; refus anonyme, enseignant et parent ; révocation du responsable ; essais RPC directs hors interface.
4. **G3 / UI :** navigation scolaire, création locale, recherche, erreurs, configuration 6e A/T1 sans enseignant, coefficient manquant, zéro publié différent de note absente, absence de publication.
5. **G4 / non-régression :** mêmes matières communes et UUID avant/après ; coefficients S4-C.3-B.6, évaluations S4-B et V1 conservés ; lint/build/CI ciblés et tests de compilation.
6. **G5 / validation :** sauvegarde et restauration indépendante démontrée (la restauration globale du dump antérieur reste non validée à cause de `pg_cron` dans un conteneur non équivalent), **GO SQL explicite et distinct**, recette réelle, puis **GO fusion et déploiement distincts**.

### État à cette date

- Écran Super Administrateur et unique matière commune « Mathématiques » : **recette visuelle OK**.
- Proposition d'autonomie des établissements : **validée par le propriétaire**.
- Modèle SQL local, API, UI et tests multi-établissements : **à implémenter/recetter**.
- Aucun SQL supplémentaire, aucune insertion de matière et aucune approbation de programme autorisés par cette validation fonctionnelle.
