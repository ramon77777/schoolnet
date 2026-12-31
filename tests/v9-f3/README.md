# V9-F.3 — corrections de recette
- Classes enseignant : réutilisation du catalogue et des listes du registre de présences.
- Dossiers annuels parent/élève : lecture du nom de la classe par l'identifiant exact de l'inscription, sans modifier les politiques de lecture des classes.
- Bulletins : navigation opérationnelle unique; les anciens spécimens restent explicitement identifiés dans les archives.

## Tests
```sh
node --experimental-strip-types --test tests/v9-f3/ui.test.mjs scripts/test-schoolnet-v8-s4d1-teacher-official-attendance.mjs tests/r25/ui-model.test.mjs scripts/test-schoolnet-v8-s4g6c4-publication-ui.mjs tests/v9-autonomy/ui.test.mjs
npm run lint
npm run build
```

La recette SQL `sandbox-ROLLBACK.sql` est réservée au bac à sable isolé qui ne contient pas de table officielle des inscriptions. Insérer textuellement le contenu de la migration `20261231082955_schoolnet_v9_f3_family_enrollment_class_labels.sql` à l'emplacement du marqueur `-- MIGRATION`, puis exécuter le script intégral dans une seule transaction. Le script annule toutes ses données et sa DDL par ROLLBACK. Ne jamais exécuter la recette de fixture en production. Le fichier de migration est la source canonique.
