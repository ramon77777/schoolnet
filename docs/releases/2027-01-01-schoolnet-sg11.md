# SCHOOLNET Général — SG-11 : classe pilote réelle préparée

**Clôture technique confirmée le 1er janvier 2027.** Le propriétaire a précisé que le projet est encore en développement : aucune présence d’élèves réels ni séance réelle n’est requise pour clôturer ce module. Nouvelle recette isolée réussie : 71 contrôles SQL intégrés puis ROLLBACK, 90 tests Node/TypeScript et 23 scénarios vidéo simulés. Le nettoyage du bac à sable est confirmé ; aucune écriture sur l’environnement principal pendant cette clôture. Les étapes avec de véritables participants mentionnées ci-dessous concernent le futur lancement, après finalisation des modules.

## Résultat

Création en production d’une classe libre **6e A**, année **2026-2027**, capacité **3**, effectif **0**. Affectation existante réutilisée pour **Yapi Bernard**, matière centrale **Français**, cours **Français — Compréhension de l’écrit — Pilote 6e**. Le choix du niveau et de l’enseignant a été confirmé par le propriétaire ; le Français est la proposition de départ retenue.

Un récit original imprimable et cinq questions sont préparés. La ressource est **masquée** dans le cours ; le quiz, créé par le Super Administrateur pour relecture de l’enseignant, est **en brouillon**, sans échéance. La fiche pédagogique générale est publique par URL, sans information personnelle ni corrigé. Aucun nouveau compte, apprenant, lien familial, dossier, abonnement, notification ou créneau n’est créé. Aucune salle vidéo n’est ouverte. La recette avec les participants réels reste à réaliser.

## Réutilisation et changement d’interface

Les RPC `admin_sg_create_group` et `admin_sg_assign_course`, les matières, comptes enseignants, droits, ressources et évaluations existants sont réutilisés. Aucun schéma, rôle, service Edge ou périmètre R2.5 permanent n’est modifié.

Dans la gestion des ressources de **Contenus**, une action **Rendre visible / Masquer** réutilise la mise à jour de `resources.visibility`. Elle demande confirmation, cible simultanément l’identifiant de ressource, le cours ouvert et l’ancienne visibilité, et refuse d’annoncer un succès si aucune ligne n’a été modifiée. Les règles d’accès existantes restent appliquées par la base. Le support pilote reste masqué après livraison.

La validation métier des propositions SG-10 est consignée dans le document d’exploitation. Elle n’active aucun traitement financier ou effacement automatique. Les prix payants restent en brouillon ; adresse et contacts officiels restent à compléter.

## Validation

| Vérification | Résultat |
| --- | --- |
| Préparation réelle, d’abord annulée puis installée atomiquement | 38 contrôles réussis à chaque exécution |
| Préservation avant/après | 22 tables contrôlées ; anciennes lignes identiques, seules les créations prévues présentes |
| Publication / masquage ciblés, vue périmée, mauvais cours, enseignant non affecté | 6 contrôles SQL réussis, annulation complète |
| Isolation des comptes apprenant et parent actuels | 9 périmètres vérifiés en lecture seule : aucun accès au cours, support ou brouillon pilote |
| Non-régression SG-7 à SG-10 | 19 tests Node réussis |
| Support | HTML analysable, récit identique à la source, aucune collecte ni script, cinq questions valides |
| TypeScript et Vite | Compilation réussie |
| Lint | 0 erreur, 12 avertissements préexistants |

Les vérifications des droits SQL utilisent des contextes de rôle contrôlés ; elles ne constituent pas une connexion personnelle de Yapi Bernard ni une séance réelle avec des apprenants. Le script de préparation se termine par `ROLLBACK` dans le dépôt, refuse une classe pilote préexistante et n’est pas destiné à être rejoué après installation. La version appliquée diffère uniquement par sa terminaison `COMMIT`.

Empreintes JSON canoniques avant/après : inscriptions **3** / `1cf4ec23306f3dba5139d83c09ea2d83`, événements **5** / `1cbb6a6a9d26b48c5048185b77cbc4d6`, affectations **3** / `945327e2cbde83041414d2e801d4ca89`, demandes **6** / `ab90e387e329a162e7ed11d5acce5fb9`. La méthode agrège les lignes JSON triées ; elle diffère de l’ancienne concaténation SG-10.

## Exploitation

Configuration et recette de séance : `docs/operations/schoolnet-general-pilot-6e.md`. Audit sans écriture : `supabase/verification/sg11_pilot_readonly.sql`. Recette de visibilité annulée : `supabase/verification/sg11_resource_visibility_rollback.sql`. Les participants nouveaux, leurs responsables et un horaire restent nécessaires avant le lancement du pilote ; aucune ancienne demande ne doit être finalisée pour simuler cette étape.
