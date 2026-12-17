# SCHOOLNET V9 — Lot 5.D, contrôle de schéma et recette navigateur
17 décembre 2026 — PR #15, branche existante. Aucun déploiement ni écriture hébergée.
 
## Catalogue Supabase réel (consultation seule)
- 167 relations inventoriées dans les schémas public, schoolnet_private, schoolnet_student_private, auth, storage. Public : 74 tables avec RLS, 5 vues. Privé principal : 48 tables avec RLS, 1 vue.
- 211 clés étrangères entrantes vers les 11 relations directement pertinentes au registre; 19 tables dans le périmètre élargi, 177 colonnes, 133 contraintes, 78 index, 30 déclencheurs, 54 politiques. Contrôle des ACL des 3 rôles API et des définitions des fonctions du registre.
- La recette automatise une reconstruction structurelle de ces 19 tables et leurs contraintes/index ; 18 déclencheurs et 37 politiques reproduits (autres modules non reconstitués), ainsi que le déclencheur Auth réel et 27 définitions de fonctions. Elle ne constitue pas un clone exhaustif de l'ensemble des services : pas de Storage binaire, pas d'autres modules pédagogiques, pas d'identifiants ou de dossiers de production.
- Situation observée : une année active, deux inscriptions actives, aucune inscription en 5e A ; aucun candidat transactionnel actif ni droit R2.5 contrôlé actif.
- Réserve bloquante statique : `admin_set_student_enrollment_status` permet de passer le dossier historique à cancelled et supprime alors le lien dans class_students. `admin_upsert_student_enrollment` et `admin_set_current_school_year` sont des autres chemins d'écriture à prendre en compte. Une transaction de récupération ne protège pas contre les écritures historiques ultérieures. Le scénario navigateur prévoit une reproduction contrôlée sous ROLLBACK.
- Le trigger de mise à jour de class_students est aussi à contrôler : il invoque set_updated_at alors que la table ne présente pas de colonne updated_at.
 
## Recette
GitHub Actions : job recovery-browser, PostgreSQL 17, Supabase GoTrue, PostgREST, vraie application Vite, Chromium headless et passerelle HTTP limitée à une fonction privée. Les élèves et comptes sont synthétiques, dans le même type de périmètres que les dossiers réels. La date est relative à l'exécution, et seule la décision utilisateur en recette est confirmée. Les deux anciens jobs restent indépendants.
 
Le rapport d'exécution et la capture sont générés par le job ; la réussite n'est pas acquise avant consultation effective du résultat CI. R2.5 et le déploiement production restent inchangés.

### Premier résultat CI (run 50016216966)
La reconstruction du catalogue, les droits limités, le démarrage GoTrue/PostgREST et les sept contrôles navigateur ont réussi, y compris HTTP 200 et préservation des données. Le dernier contrôle SQL de la RPC legacy a renvoyé cancelled mais sa lecture de preuve sous le rôle authenticated a été refusée (42501) : ce rôle n'a effectivement pas d'accès direct à student_enrollments. La transaction de test n'a pas été validée. Correction : observation de l'état à l'intérieur de la même transaction par le propriétaire de la base jetable après RESET ROLE, puis ROLLBACK. Aucune évolution des droits API.
