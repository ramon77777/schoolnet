# SCHOOLNET V8 — S4-G.6-C / Acteurs et recette fonctionnelle groupée
08/12/2026. Base 2455557e904569f1995d51a30e56cb4196c5adbf : 7/7 CI SUCCESS. Pas de GO principal.

## 1. Périmètre et préflight
Collège Test Code Auto, 6e A, 2026-2027, T1, dossier fictif approuvé R3/v11. R1/R2 conservés. Requête d'audit sans identifiants dans le résultat: supabase/verification/s4g6c_actor_readiness_READONLY.sql.
Résultat vérifié: {"pilot_cases":1,"expected_approved_r3_v11":1,"matching_current_pdf_visa_metadata":1,"active_school_admins":1,"additional_admin_candidates_single_school":0,"missing_admin_candidates":2,"eligible_linked_parent_candidates":1,"eligible_student_candidates":1,"publication_tables_present":0}.
Contraintes d'affiliation uniques par (school_id,user_id), non par rôle. Le service schoolnet-admin-invitation v6 est actif. Utiliser le parcours Super Admin /app/admin/school-invitations, préparer une invitation pour chaque responsable distinct et activer dans une session séparée. Ne pas détourner admin-create-user V1, promouvoir un utilisateur existant ni envoyer d'invitation avant autorisation. Aucun identifiant de compte supplémentaire ou adresse inventés.
Les recettes Auth/Storage/Deno positives et runtime Edge exact négatif sont réussies. Le runtime hébergé et le navigateur restent non recettés; garde C4 DEV + opt-in + loopback exact + projet exact + rôle réel maintenue.

## 2. Registre d'habilitations proposé (GO séparé)
| Acteur | Rôle | Habilitation dossier |
|---|---|---|
| Enseignant principal existant | teacher | submit existant, aucune publication |
| Approbateur existant | school_admin | decide existant; finalisation originale |
| Responsable autorisations à créer | school_admin | authorize_publication et annulation motivée |
| Responsable publication à créer | school_admin | execute_publication, withdraw |
| Parent lié existant | parent | accès nominatif avec parent_link_id exact |
| Apprenant existant | student | accès nominatif, inscription active |
| Témoins A/B fictifs en CI | parent/student | aucun accès |
Trois mandats privés et deux accès familiaux. Identités distinctes, affiliation active unique à l'établissement pilote, vérifier membership_id/assigned_at et lien exact avant attribution. Aucun nouveau droit submit/decide, pas d'auto-attribution. Durée proposée 7 jours, plafond SQL 30 jours; demande <=24h, reçu <=90s. Révocation motivée, historique conservé. Expiration de mandat de publication seule ne coupe pas la lecture d'un document déjà publié; révocation explicite oui; vérifier la validité de l'accès familial à chaque lecture. Retrait préalable et nouvelle révision avant republication. Rétention et durée doivent être confirmées. Ne pas créer d'autres comptes hébergés pour répéter les témoins déjà éprouvés en CI.

## 3. Recette groupée navigateur (non exécutée)
Prérequis: sauvegarde/restauration à lever, SQL dormant, deux Edge déployées et vérifiées, habilitations et activation approuvées séparément. Sessions distinctes, un spécimen seulement, aucune écriture automatique ni réexécution silencieuse. Routes school/bulletin-publication, parent/published-bulletins, student/published-bulletins sous /app.
| ID | Acteur | Attendu |
|---|---|---|
| F1 | Parent et apprenant | Avant publication, liste vide |
| F2 | Approbateur | R3 approuvée, PDF visé, non publié; pas de bouton autoriser/demander |
| F3 | Responsable autorisations | Autoriser la publication, confirmation; reste non publié |
| F4 | Responsable publication | Actualiser, demander, confirmer; pas de finalisation |
| F5 | Approbateur | Actualiser, publier et confirmer; spécimen publié |
| F6 | Parent et apprenant | Un document autorisé, téléchargement original, contrôles SHA/taille |
| F7 | Témoin/enseignant | Aucun accès indu ni action; réutiliser preuve A/B CI si aucun témoin hébergé autorisé |
| F8 | Responsable publication | Retirer; motif >=5 caractères et confirmation |
| F9 | Parent et apprenant | Après actualisation liste vide et nouveaux téléchargements refusés |
| F10 | Approbateur/lecture seule | R3/v11 approuvé, trois PDF/visas préservés, pas de republication même révision |
Annulation d'autorisation et scénarios négatifs déjà couverts en CI, ne pas répéter systématiquement sur poste. Vérifier responsive sur F6/F8. Les copies déjà téléchargées ne sont pas rappelables. En cas d'erreur arrêter les écritures, relire l'état. Partager uniquement résultats, sans PDF ni secrets.

## 4. Séquencement
Sauvegarde PostgreSQL du 08/12 réussie (catalogue lisible seulement). Copie/contrôle Storage et restauration indépendante reportés sur demande du propriétaire, pas supprimés; bloquent la mise en service hébergée. Registre et recette préparés, non exécutés. Aucun compte, mandat, destinataire, migration, déploiement, merge main ni activation. Avant généralisation: règles nationales, multi-élèves et établissements, inscriptions/périodes, rétention. Ne pas relancer les anciens tests fonctionnels pour cette préparation documentaire.
