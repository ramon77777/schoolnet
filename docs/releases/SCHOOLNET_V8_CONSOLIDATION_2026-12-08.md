# SCHOOLNET V8 — Consolidation / plan de livraison R1–R3
08/12/2026. Propriétaire approuve la consolidation avant LIVE. Issue #39.
## Baseline en production (vérifiée)
- Vercel alias schoolnet-snowy.vercel.app READY production, main e2824230e12dcc044f8db6aae3ce2feb2f7a59d6, livraison du 25/11/2026. Supabase principal schoolnet_2.0 PG17.6 ACTIVE_HEALTHY.
- Bulletin tête 4125b7e747526a2345c126c18f32f778476c8ee6 : 8 CI et 8/8 recette isolée publication; SQL pilote précédent et PDF/visas R1–R3 installés. Publication SQL/tables/Edge non installées. 
- Planning tête 459704d610af58bf56a6d0f506176d13960fd036 : 218 contrôles SQL cumulés (SHA distincts), CI UI et 8/8 recette utilisateur. Aucun school_id rooms/timetable_slots ni RPC nouvelle installé.
- 20 migrations supplémentaires de la branche bulletin apparaissent au registre hébergé, du 30/11 au 07/12 inclus (mêmes versions/noms, pas une preuve de contenu SQL égal). Ne pas les rejouer ni réparer les versions. Historique hébergé préexistant à rapprocher séparément.
- supabase/migrations/20261130091246_schoolnet_v8_s4c3c_official_general_averages_20261130.sql
- supabase/migrations/20261201073619_schoolnet_v8_s4c3c_local_academic_subjects.sql
- supabase/migrations/20261201075138_schoolnet_v8_s4c3c_catalog_selection_auto_codes.sql
- supabase/migrations/20261201082420_schoolnet_v8_s4c3c_public_subject_bridge.sql
- supabase/migrations/20261201083447_schoolnet_v8_s4d1_official_attendance_overview.sql
- supabase/migrations/20261201085914_schoolnet_v8_s4d2_official_report_readiness.sql
- supabase/migrations/20261201115636_schoolnet_v8_s4d1_teacher_official_attendance.sql
- supabase/migrations/20261201121434_schoolnet_v8_s4g1_class_principal_mandate.sql
- supabase/migrations/20261201122856_schoolnet_v8_s4g2a_teacher_assessment_coefficient_ownership.sql
- supabase/migrations/20261201124708_schoolnet_v8_s4g2b1_regulatory_coefficient_registry.sql
- supabase/migrations/20261201125539_schoolnet_v8_s4g3_annual_average_preview.sql
- supabase/migrations/20261201130823_schoolnet_v8_s4g4a_pedagogical_bulletin_drafts.sql
- supabase/migrations/20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql
- supabase/migrations/20261202081748_schoolnet_v8_s4g6b_hosted_private_pdf.sql
- supabase/migrations/20261204141446_schoolnet_v8_s4g6b21_hosted_ranking_preview.sql
- supabase/migrations/20261204142814_schoolnet_v8_s4g6b22_subject_visa.sql
- supabase/migrations/20261204143502_schoolnet_v8_s4g6b23_council_decisions.sql
- supabase/migrations/20261204154224_schoolnet_v8_s4g6b24_identity_attendance.sql
- supabase/migrations/20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql
- supabase/migrations/20261207125821_schoolnet_v8_s4g6b26_automation.sql
## Intégration
Branche release/schoolnet-v8-consolidation-20261208, merge explicite des deux SHA validés. 53 fichiers planning comparés à main; seuls router et DashboardLayout chevauchaient la branche bulletin. Reprise des routes/menus de chaque branche; préservation de toutes les gardes laboratoire et publication. Écritures legacy calendrier : deux transports exclusifs à choix statique de build, pas de fallback ni replay. Avant installation E.1, conserver exactement les quatre fonctions V1 du main (renommées en interne); après SQL de coupure, sélectionner RPC sans possibilité de retour automatique au transport direct. SCHOOL_TIMETABLE_LEGACY_RPC_READY=false et SCHOOL_TIMETABLE_RELEASED=false; V2 impossible sans sélection RPC. Branch preview Vercel désactivée; aucun déploiement explicite; previews historiques éventuelles non inspectées. Tests de contrats et deux laboratoires existants réexécutés en CI sur le merge, pas de nouvelle recette PC hors régression. Aucun compte/DDL/DML en principal ni merge main.
## Livraison par tranches (aucune activation implicitement autorisée)
R1 : frontend des fonctions SQL installées (moyennes générales, matières, présences, gouvernance, moyennes annuelles et préparation des bulletins). Revue des routes, disponibilité réelle des RPC, guard production/role, données officielles, compatibilité V1, tests sur build final et recette réelle groupée. Ne pas présenter les capacités du pilote borné comme des fonctions généralisées. Gardes localhost et réserves de publication inchangées; les opérations pilote restent non accessibles depuis le frontend public tant qu'une livraison dédiée n'a pas été qualifiée. 
R2 : bulletins pilote approuvés et publication contrôlée S4-G.6-C. Sauvegarde/restauration, installation SQL dormante éprouvée, Edge bundles exacts, preuve config API privée, deux responsables distincts manquants, mandats/access nominatif, activation explicite, UI pilote hébergée dédiée à qualifier sans simplement lever DEV. F1–F10 avec vrais acteurs et données de test, retrait. Généralisation multi-établissements et production PDF de bulletins officiels restent un chantier distinct du pilote. 
R3 : salles/planning V2. Qualifier Auth réelle, intégration migrations, empreinte concurrente, consommateurs legacy, paquet atomique et stratégie rollback (retour frontend seul incompatible avec ACL après coupure). Préparer build en avance, maintenance, cutover coordonné SQL/transport, puis V2; postflight V1 et 4 acteurs. Ne pas fusionner le build R3 prématurément.
## Sauvegarde privée
Archive DB du 08/12 catalogue lisible, SHA existant, restauration réelle non prouvée. Inventaire métadonnées Storage le 08/12 : 8 buckets, 27 objets; bucket pilote privé 3 objets, 67 099 octets. Les octets ne sont PAS inclus dans le dump PostgreSQL. Sauvegarder et contrôler les fichiers hors Git/CI/chat, et restaurer sur cible indépendante compatible Supabase (ne pas relancer la restauration brute qui a échoué sur objets gérés). Aucune branche Supabase de test disponible (main seulement). Ne pas créer un service payant ni restaurer le principal. Vérifier tous les objets et paramètres Auth/Storage nécessaires; preuve minimale avant R2/R3 et plan de retour R1. Le script historique Verify-Pilot-Pdf-Backup est réutilisable pour les 3 PDF; jamais demander de mots de passe/archives privées dans le chat. 
## Portes
C0 inventaire & intégration code; C1 sauvegarde/rollback; C2 R1 candidate et tests réels; C3 R2; C4 R3; C5 recette production. LIVE suspendu jusqu'à consolidation. Seuls C0 et préparation de CI réalisés ici. GO de principe ne remplace pas les GO distincts après vérification des prérequis. 
