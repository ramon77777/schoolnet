# SCHOOLNET Général — SG-4 et SG-5

Les classes libres disposent des affectations enseignant/matière/cours et utilisent les moteurs pédagogiques existants. Le Super Administrateur prépare les cours dans « Classes des apprenants libres » ; les enseignants retrouvent leurs classes, leurs élèves et leurs cours habituels. L'apprenant accède aux cours de sa classe vérifiée sans copie d'inscription dans course_enrollments.

## Livraison

- Réutilisation de class_teachers, course_teachers, course_subjects et academic_subjects. Aucune nouvelle table d'affectation parallèle. Un journal privé conserve les créations, désactivations et réactivations.
- Attribution centrale, année courante, matière centrale active et profil enseignant vérifiés côté serveur. Doublons refusés ; les classes historiques et les établissements sont exclus du parcours libre.
- Cours, chapitres, ressources, quiz, devoirs, évaluations, suivi et tableaux de bord apprenants raccordés au catalogue serveur. Le détail du cours enseignant utilise le registre actif de sa classe libre ; les anciens cours conservent leurs inscriptions explicites.
- Désactivation/réactivation des cours et affectations, protection des brouillons et ressources masquées, refus des soumissions hors classe. Aucun changement du périmètre R2.5.
- Agenda et programmation vidéo existants réutilisés. Le service schoolnet-live vérifie aussi l'autorisation du cours libre avec le JWT de l'appelant avant tout accès au fournisseur. Cette vérification protège les nouvelles entrées ; elle ne constitue pas une nouvelle fonction d'expulsion des participants déjà connectés.

## Qualification

- 53 contrôles SQL réussis dans schoolnet-auth-sandbox : définitions de colonnes et fonctions de production, politiques de lecture/écriture des moteurs existants, rôles authenticated distincts, affectations, droits, ressources, brouillons, soumissions quiz/devoirs, programmation vidéo, validation d'un créneau, désactivation/réactivation et compatibilité des anciens cours.
- Recette entièrement exécutée dans UNE transaction avec ROLLBACK. Aucun utilisateur de recette ni table de recette persisté.
- 36 tests de régression ciblés réussis (cours unifiés, présences officielles, labels du registre, écrans V9-F.3 et modèles d'agenda).
- 23 scénarios de transport vidéo simulés réussis, dont le contrôle JWT des classes libres et deux refus avant tout appel fournisseur. Aucun nouveau coût vidéo de recette.
- Compilation TypeScript/Vite réussie ; lint sans erreur et 12 avertissements préexistants. Le poids du bundle conserve l'avertissement Vite connu.

## Production

Migration `20270101091257_schoolnet_sg4_sg5_free_pedagogy.sql` installée. Service existant `schoolnet-live` déployé en version 12, vérification JWT conservée. Aucun compte, classe, cours, invitation ni séance fictifs créés en production ; journal SG-4/SG-5 vide au contrôle de livraison.

Les trois inscriptions annuelles, leurs cinq événements et les affectations d'apprenants ont des empreintes de contenu identiques avant/après migration. Le contrôle anonyme de la nouvelle API d'affectation est refusé.

## Rejouer la recette

Exclusivement dans le bac à sable dépourvu des tables pédagogiques de production : BEGIN ; `supabase/verification/sg45_pedagogy_sandbox_fixture.sql` ; migration SG-4/SG-5 sans BEGIN/COMMIT ; `supabase/verification/sg45_pedagogy_sandbox_tests.sql` ; ROLLBACK. La fixture reconstitue temporairement les tables manquantes et leurs politiques ; elle ne remplace pas un environnement intégral de production.

La recette visuelle multiutilisateur avec une première classe libre et ses véritables admissions relève de SG-7. Elle reste à faire avant l'ouverture générale ; aucune admission existante ne doit être finalisée automatiquement pour cette recette.
