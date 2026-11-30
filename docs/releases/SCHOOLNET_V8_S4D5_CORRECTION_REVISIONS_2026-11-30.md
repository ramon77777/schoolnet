# SCHOOLNET V8 S4-D.5 — Révision du bulletin après refus / correction

**30 novembre 2026 — environnement local jetable uniquement.**

## Objet
Compléter le laboratoire de validation déjà éprouvé par la PR #78, et non développer un autre générateur. Le décideur peut refuser ou demander une correction motivée. Le détenteur d'un mandat \`submit\` peut ensuite reprendre le même dossier **uniquement lorsqu'une source de résultats scolaire V2 est corrigée et complète côté PostgreSQL**.

## Données et états immuables
- \`row_version\` est le numéro de contrôle de concurrence du **dossier**.
- \`document_revision\` est le numéro de **révision du bulletin**, indépendant du compteur technique.
- Un nouveau \`school_bulletin_v2_snapshots\` (avec révision 2, 3...) est inséré en base ; le précédent n'est ni effacé ni réécrit.
- Événement immuable \`revision_started\` ajouté au journal. Les motifs du refus et de demande de correction précédents sont conservés.
- Le nouveau dossier passe **à \`draft\`** et les colonnes \`requester_id\`, \`approver_id\`, \`publication_authorizer_id\` repassent à \`NULL\`. Le demandeur doit **soumettre à nouveau** ; un **autre** décideur doit approuver la nouvelle révision.
- SQL bloque si la source n'a pas changé (\`S4D5_NO_NEW_SCHOOL_RESULTS\`), si les résultats ne sont pas complets, si la politique ne convient plus, si l'utilisateur n'a plus de mandat ou si la version optimiste est dépassée. Pas de reprise après approbation/diffusion.

## Autorisations et provenance
La RPC expérimentale \`schoolnet_bulletin_v2_prototype_restart_revision(uuid,integer,text)\` ne reçoit **aucun actorId**, aucun score, aucune identité élève en entrée. Le JWT \`auth.uid()\` et la délégation \`submit\` en cours de validité sont revérifiés, même pour une requête idempotente répétée. L'ancien moteur serveur \`schoolnet_private.school_report_card_preview\` est la seule source de notes/moyennes calculées.

Le SQL est dans \`tests/s4d3m/disposable-revision-restart.sql\` et s'installe uniquement via le script de **Supabase Docker local vierge**, toujours verrouillé sur \`http://127.0.0.1:55421\`. Il n'existe aucune migration de production de ce sous-lot. Aucune note réelle de SCHOOLNET n'est touchée.

## Interface laboratoire
Un bouton « Reprendre avec de nouveaux résultats » apparaît après demande de correction ou refus à l'utilisateur mandaté. Il ne permet pas de saisir ou modifier des notes. L'écran distingue la version technique du dossier du numéro de révision du bulletin et complète l'historique avec \`revision_started\`.

## Contrôles
GitHub Actions vérifie :
- les contrats de sécurité et le build TypeScript/Vite ;
- le laboratoire initial S4-D.3l (13 tests JWT/PostgreSQL) toujours fonctionnel ;
- la reprise sur un **élève fictif** avec score d'origine \`0\` reconnu comme une note valide ;
- l'échec de la reprise sans changement, puis le succès après modification **dans Docker seul** d'une note publiée fictive ;
- deux snapshots de révisions 1 et 2, empreintes différentes, impossibilité d'altérer le premier snapshot ;
- anti-rejeu, conflit de version, deuxième approbation obligatoire, interdiction de reprise après approbation et rejet après révocation de mandat ;
- zéro PDF, zéro publication réelle, zéro accès famille.

La CI exécute d'abord le test initial qui laisse A3 en brouillon et révoque la délégation du décideur, puis le nouveau test qui vérifie le refus dû à la révocation et restaure seulement cette appartenance **dans la même base Docker fictive**.

## Ce que cette étape ne livre PAS
Pas de saisie d'évaluations scolaires dans l'interface du bulletin ; pas d'appréciations officielles, PDF/Storage, signature, émission, retrait ou diffusion parents/élèves. Le refus/reprise reste un mécanisme métier testé, non un bulletin administratif émis.

**Livraison contrôlée** : PR empilée sur #78/#77/#76, distincte des PR #74 et #75. Aucune fusion vers \`main\`, aucun SQL Supabase principal, aucun déploiement Vercel et aucune reprise des travaux de sauvegarde R2. La publication contrôlée et les PDF privés demeurent des jalons ultérieurs séparés.
