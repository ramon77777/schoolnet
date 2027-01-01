# SCHOOLNET Général — SG-2 et SG-3 (2027-01-01)

## Périmètre
- Circuit d'admission des apprenants libres : comptes existants et activés par e-mail ou accès sans e-mail vérifié ; sélection confirmée par le Super Administrateur ; création transactionnelle d'une nouvelle inscription annuelle, numéro et journal de l'inscription existants, finalisation familiale existante.
- Classes libres distinctes des établissements et des classes historiques. Année courante, 16 niveaux existants, capacité 15 par défaut (1–100 paramétrable), proposition d'une classe ayant de la place ou prochain nom A–ZZ. Les noms historiques non classifiés sont réservés dans le même niveau/année ; aucune conversion ou reprise d'inscription historique.
- Le registre classique reste disponible ; les nouvelles inscriptions libres passent uniquement par les demandes vérifiées. Les anciennes classes peuvent être consultées et leurs enseignants gérés. Le compte utilisateur est créé sans affectation implicite.
- Affectation scolaire pédagogique, ressources et cours des groupes libres (SG-4 et SG-5) hors périmètre de cette livraison.

## Qualification
- 34 assertions SQL dans le bac à sable, schéma du registre et fonctions de production réutilisés temporairement. Identité correcte, capacité, proposition, idempotence, annulation atomique, séparation, rôles et lectures RLS. Tous les ajouts de recette annulés avec ROLLBACK.
- 85 tests de régression comptes, invitations, activation et liens familiaux ; build TypeScript/Vite réussi ; lint sans erreur (12 avertissements connus). Aucun compte, cours ou paiement réel créé.
- Migration production 20270101081624_schoolnet_sg2_sg3_free_admissions : 5 RPC administrateur, protections de classe et d'inscription, aucune écriture de données historiques. 3 inscriptions et 5 événements inchangés par empreinte de contenu. Aucun nouveau signalement sécurité Supabase (4 existants).
- Prévisualisation réelle sans écriture : 4 classes historiques/d'établissement, aucun groupe libre existant, 16 niveaux. Une demande 4e avec accès activé propose 4e A ; les demandes dont les deux comptes ne sont pas activés restent bloquées.

## Rejouer les tests SQL
Uniquement dans un bac à sable isolé dépourvu des tables du registre, avec année courante et niveau 6e. Dans UNE transaction : BEGIN ; fixture `supabase/verification/sg23_admission_sandbox_fixture.sql` ; migration SG sans ses BEGIN/COMMIT ; `supabase/verification/sg23_admission_sandbox_tests.sql` ; ROLLBACK. Ne jamais lancer cette fixture en production. La recette ne crée aucun compte exploitable ni invitation.
