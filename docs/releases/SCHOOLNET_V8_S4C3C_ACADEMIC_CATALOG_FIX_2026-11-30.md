# SCHOOLNET V8 / S4-C.3-C — correction ciblée : matières académiques indépendantes des enseignants

**Date : 30 novembre 2026.** PR #74, **brouillon non fusionné**. Correctif autorisé par le propriétaire de SCHOOLNET. **Aucune écriture au Supabase principal** dans le cadre de ce correctif, aucune publication de bulletin et aucun déploiement.

## 1. Anomalie métier confirmée sur le vrai établissement

L'administrateur scolaire a ouvert « Moyennes générales officielles » (Collège Test Code Auto, 2026-2027, classe 6e A, T1) et « Définir les matières ». **Seule « Mathématiques » était proposée.** Dans la base Supabase principale, le référentiel scolaire `public.academic_subjects` contient 1 matière active (Mathématiques), et la seule affectation enseignant/matière/classe active est Mathématiques. Le catalogue **distinct** du site public `public.public_subjects` contient 15 matières ; ces dernières ne constituent pas automatiquement un programme officiel de 6e.

Le code précédent construisait les classes et les matières proposées à partir de `schoolnet_school_grading_configuration.subjects`, alimenté par les affectations d'enseignants actives. Cela confondait **matières attendues** et **enseignants affectés**, empêchant notamment de choisir une matière obligatoire sans enseignant ou une classe qui n'a pas encore d'affectations.

## 2. Correction au périmètre strict S4-C.3-C

- `src/features/schools/lib/schoolOfficialSubjectCatalogModel.ts` : modèle et validation stricte du référentiel, filtrage des classes par année indépendamment des enseignants, signalement des affectations **à titre purement indicatif**.
- `src/features/schools/lib/schoolOfficialSubjectCatalogApi.ts` : charge via **les tables existantes et leurs policies RLS** les classes officielles du **seul établissement autorisé** et la liste **globale active** des matières `academic_subjects`. Aucun nouveau droit, aucun nouveau RPC, aucune table, aucune migration ; absence de fallback ou de données factices.
- `LocalSchoolOfficialGeneralAverages.tsx` : attend **ensemble** les paramètres de notation et le catalogue académique, refuse les réponses hors périmètre, propose les matières actives indépendamment des enseignants, garde les vrais coefficients/évaluations du serveur, étiquette « Enseignant non affecté — configuration à compléter » et avertit lorsque le référentiel n'est pas suffisamment renseigné. Les actions enregistrer/approuver conservent les confirmations, contrôles et RPC existants. Un coefficient manquant ou une évaluation absente n'est jamais inventé(e).
- `AdminAcademicSubjects.tsx`, route `/app/admin/academic-subjects` et lien de l'administration centrale : ajout **manuel et explicite** des matières manquantes par le **Super Administrateur** existant (`role=admin`), en s'appuyant sur la policy RLS `academic_subjects_admin_all` existante. Vérification des doublons, code unique et confirmation avant écriture. Les `school_admin` ne reçoivent **aucun** droit d'écriture dans le référentiel académique global.
- Aucune matière du site public n'est copiée automatiquement. Un enregistrement dans le référentiel académique global **n'ajoute pas** la matière à une classe, ne l'affecte à aucun enseignant et **n'approuve pas** le programme. Le choix du programme officiel reste une action distincte de l'administrateur d'établissement, avec l'année, la classe et la période correctement vérifiées.

## 3. Sécurité et non-régression

- `public.classes` : lecture de la classe par `school_id` et `learning_context='school'`, contrôlée côté PostgreSQL par la policy existante `classes_select_school_admin_own_school`. L'API refuse toute ligne hors établissement.
- `public.academic_subjects` : lecture RLS existante, écriture réservée à l'administrateur général via `academic_subjects_admin_all`.
- Les fonctions C.3-C de calcul de moyennes, les notes, coefficients, affectations enseignants, élèves, bulletins et admissions n'ont pas été modifiés.
- Pas d'accès par compte démo ou rôle non habilité ; aucun droit scolaire obtenu par simple consultation du catalogue de matières.
- **17 tests ciblés** : isolation écoles/classes, absence d'affectations, matières disponibles sans enseignant, rôles, interdiction d'import automatique, restrictions de publication. En plus, CI de non-régression C.3-C, calcul, coefficients, lint, build et tests réels Auth/JWT sur Supabase jetable.
- Le **SQL S4-C.3-C est déjà installé** sur le Supabase principal depuis la migration `20261130091246` ; **ne pas réinstaller** ni pousser une nouvelle migration pour ce correctif d'interface.

## 4. Recette locale à faire avec les comptes réels

1. Synchroniser la branche `feature/schoolnet-v8-s4c3c-release-candidate-20261130` dans `D:\Bakary\10 autres\schoolnet-tests`. Exécuter `npm run qa:v8-s4c3c-catalog` et `npm run build` après validation CI.
2. Démarrer `npm run dev`. Compte **Super Administrateur** existant : aller dans `/app/admin/academic-subjects`. Vérifier que Mathématiques figure dans la liste. **Ne pas saisir de matières inventées** ; si le programme officiel a été confirmé, saisir **manuellement** chaque matière nécessaire avec son code, puis confirmer l'ajout.
3. Se connecter avec le **vrai administrateur d'établissement**, `/app/school/official-general-averages`, année 2026-2027, classe 6e A, T1. Cliquer « Définir les matières » : les matières actives nouvellement enregistrées doivent apparaître **même sans enseignant affecté**. Vérifier les badges « Enseignant non affecté » et ne sélectionner que les matières réellement attendues.
4. **Ne pas cliquer sur « Approuver le programme » avant d'avoir vérifié l'exhaustivité de la liste officielle**. Vérifier ensuite les coefficients et évaluations ; une matière non calculable doit rester incomplète, jamais assimilée à 0/20.
5. Tester l'accès hors rôle et la séparation écoles. Transmettre uniquement des captures et résultats de tests non sensibles.
6. Après validation de la recette métier complète, solliciter **l'accord distinct** pour fusion `main` et Vercel.

## 5. Suivi

R2 — migration existante installée et non réexécutée ; correction du catalogue effectuée sur **la branche de recette seulement**. Les **15 matières du site public ne constituent pas un programme académique validé**, et la liste officielle de 6e doit être confirmée par l'établissement, pas devinée par le logiciel. Les éventuelles anomalies d'année scolaire globale `is_current` sont suivies séparément.
