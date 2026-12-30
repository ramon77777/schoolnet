# SCHOOLNET V9 — R2.5 circuit opérationnel consolidé
30 décembre 2026 · Candidat sur la branche existante, **non installé, non activé**.

Ce document prévaut sur les états intermédiaires du dossier r25-operational, notamment sur le plafond initial de 80 matières (plafond du moteur réel : 60), et décrit uniquement les nouvelles fonctions opérationnelles. Les circuits et fichiers historiques restent en place.

## Circuit
1. Programme approuvé et inscription officielle courante, notes et coefficients du moteur en production. Visa par chaque enseignant; synthèse principal; approbation administrative distincte.
2. Conseil effectivement tenu; confirmation identité et assiduité; instantané PDF A4 non signé, signatures et cachet manuscrits.
3. Sélection explicite des destinataires réellement habilités (élève et liens parents). Demande immuable, valable 5 minutes, limitée et rejouable si identique. Le worker génère lui-même les octets depuis la source figée, vérifie l'empreinte, écrit sans écrasement, relit en privé, confirme la source, session et habilitations, puis enregistre la publication. Aucun lien public ou URL signée.
4. Accès famille depuis les pages bulletins existantes. Chaque preuve contrôle l'inscription et le lien courant exact, la session, le retrait, l'année habilitée et l'objet privé. Nouvelle vérification après lecture Storage. Révocation des futurs accès, pas des copies déjà téléchargées.
5. Retrait motivé préalable à la correction si publié. Réouverture append-only, nouveaux visas pour toutes les matières, nouvelle synthèse/approbation/conseil/freeze; numéro de révision incrémenté. Pas de republication automatique. L'ancienne version reste immuable.
6. Aucun effet sur les inscriptions, aucune émission de notes, visa ou conseil automatique. Le dossier T1 historique du Collège Test Code Auto reste à part. Le T2 réel doit être configuré et alimenté par les personnels habilités.

## Qualification effectuée
- 27 contrôles pédagogiques, 17 documentaires et 36 publication/accès/révision = 80 contrôles SQL dans une transaction Supabase isolée, annulée intégralement. Démonstration revision 2, révocation lien supprimé/remplacé, retrait, refus d'accès direct SQL Storage, action service-only, hash et objet requis, sans modification des inscriptions/du dossier historique.
- 21 tests Node réussis, dont les 7 nouveaux tests de transport de publication/téléchargement, octets générés par le vrai renderer; I/O HTTP/Storage simulées. Un faux objet SQL dans une transaction ne constitue pas un fichier réel Storage.
- TypeScript sans erreur, lint ciblé sans erreur, builds Vite flag fermé/ouvert; avertissement de gros chunk JS préexistant. Pas de recette navigateur du nouveau circuit, ni d'Edge HTTP/Storage réellement déployé. Ne pas déclarer la production qualifiée.
- Production constatée READY sur main b5a4e498; 3 inscriptions, empreinte inchangée 2dfbaba043417c502df58ac232eabb37; 1 dossier historique du collège. Tables opérationnelles absentes. Bucket PDF privé, limite 1 MiB, MIME PDF. Le JWT des trois services reste vérifié.

## Livraison restant à qualifier
G3 : tableau de bord Supabase du 30/12/2026, offre Free : aucune sauvegarde planifiée incluse, restauration native vers nouveau projet nécessite Pro et sauvegardes physiques. Aucun changement de plan. Alternative sans abonnement : sauvegarde logique sécurisée hors production (schéma, données/roles nécessaires, Auth, fichiers Storage réellement exportés et manifestes), restauration isolée et contrôle indépendant des comptes, relations, volumes, empreintes, fichiers et configuration. Les secrets de service doivent être gérés à part et ne doivent jamais rejoindre GitHub. Ne jamais restaurer sur la production pour tester. Ne pas confondre une réactivation de projet avec une restauration.

Ne pas appliquer ce dossier via un push Supabase ni fusionner dans main avant qualification et accord. Après G3, préparer migration atomique avec les versions dans cet ordre :
- pedagogy/sql/r25_operational_scope_guard_CANDIDATE_ONLY.sql (60 matières, **pas** l'ancien garde à la racine);
- pedagogy/sql/r25_op_projection_CANDIDATE_ONLY.sql ;
- pedagogy/sql/r25_operational_workflow_CANDIDATE_ONLY.sql (inclut reopened);
- document/sql/r25_operational_document_sources_CANDIDATE_ONLY.sql ;
- document/sql/r25_operational_document_workflow_CANDIDATE_ONLY.sql (snapshot par approbation) ;
- publication/sql/r25_operational_publication_CANDIDATE_ONLY.sql.
Ces fichiers n'accordent aucun accès API. Les GRANT exacts nécessaires sont listés dans le script de recette, à reprendre dans la migration d'ouverture revue; aucun GRANT global. Les fonctions privées existantes r25_family_recipient_current, s4g6b_object_fingerprint et sessions doivent correspondre aux fonctions vérifiées. Le fichier de recette publication/tests/qualification-rollback.sql est uniquement pour le bac à sable dont toutes les fixtures sont absentes. Jamais production.

Raccorder et qualifier les trois fonctions Edge existantes avec bundles complets (_shared/r25OperationalRelease.mjs et renderer importé), nouvelles routes additives et verify_jwt=true. Déployer d'abord fermées, configurer explicitement les 3 flags SCHOOLNET_R25_OPERATIONAL_PDF_ENABLED, SCHOOLNET_R25_OPERATIONAL_PUBLICATION_ENABLED, SCHOOLNET_R25_OPERATIONAL_FAMILY_ENABLED après validation. Le code est lié au projet de production exact; la recette HTTP doit utiliser une variante de build explicitement limitée au bac à sable, sans modifier son JWT. Tester accès refusés et après retrait, validation bytes/hash réelle, gestion d'échec et retrait; contrôler les objets privés orphelins issus des demandes interrompues (aucune suppression automatique). Ensuite déployer frontend VITE_R25_OPERATIONAL_ENABLED=true uniquement lorsque le périmètre réel a été validé; activer par année/école expressément autorisée. Contrôler Vercel, historique, inscriptions, rôles et le vrai Collège Test Code Auto. Pas de saisies fictives en production.
