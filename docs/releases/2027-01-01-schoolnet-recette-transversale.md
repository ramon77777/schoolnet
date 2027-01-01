# SCHOOLNET V9 — Recette transversale et clôture technique
**Date : 1er janvier 2027. Base : `606ec473a93e4d2ef8b5c18345fdd492b0cd1f9e`.**

## Périmètre et résultat

Suite au mandat du propriétaire, la recette exploite les tests existants, sans nouvel apprenant ni modification des inscriptions, sans activation R2.5 et sans ouverture en exploitation.

| Contrôle | Résultat |
| --- | --- |
| Première passe transversale | 1 088/1 095 |
| Dernière passe, même périmètre (115 fichiers) | **1 095/1 095**, aucun échec ni test ignoré |
| ESLint | 0 erreur, 12 avertissements préexistants |
| TypeScript / Vite | Réussis ; avertissement de taille du bundle à optimiser ultérieurement |

Quatre assertions historiques ont été ajustées à l'architecture déjà en place, sans modifier le code d'exécution : S4-B.2 et S4-B.3.B4 utilisent le catalogue RPC ; S4-B.2-R utilise l'effectif RPC avec contrôle serveur ; S4-D.5 conserve la publication expérimentale déléguée à son composant local protégé. Les garde-fous de rôle, d'accès aux anciennes inscriptions individuelles et d'absence de repli vers un accès direct restent testés. Les trois échecs liés aux objets Git historiques disparaissent une fois les références complètes disponibles. Aucune assertion de clôture historique n'a été supprimée.

## Recette SQL du lot 6, bac à sable uniquement

Les scripts existants de `scripts/qa-s6cde/sql/` ont été enveloppés chacun dans sa propre transaction BEGIN/ROLLBACK. Données synthétiques, aucune écriture sur les inscriptions existantes ni appel réel à un prestataire.

| Sous-module | Contrôles SQL | Décision |
| --- | ---: | --- |
| 6.C.1 — Instruction | 97/97 | Clôture technique |
| 6.C.2 — Décision | 95/95 | Clôture technique |
| 6.C.3 — Contestation / recours | 99/99 | Clôture technique |
| 6.D — Communication familiale | 48/48 | Clôture technique, activation maintenue fermée |
| 6.E — Suivi administratif | 50/50 | Clôture technique |
| Total | **389/389** | |

6.C.4 : la recette de non-régression des interfaces du catalogue et des politiques est incluse dans les 1 095 tests. Le paramétrage réglementaire effectif n'est pas autorisé par cette clôture. Le lot 6 ne déclenche aucune sanction automatique, aucun envoi familial réel ni délai réglementaire automatique.

Après ROLLBACK : 21 profils initiaux retrouvés ; aucun compte Auth, profil, établissement, classe, affectation ou incident aux identifiants réservés aux cinq recettes ; aucune table temporaire de résultat persistante. Le bac à sable ne contient pas la table réelle des inscriptions.

## Intégrité de l'environnement principal

Contrôle en lecture seule par comparaison avec les empreintes JSON canoniques consignées dans le rapport SG-11 :

| Périmètre | Nombre | Résultat |
| --- | ---: | --- |
| Inscriptions officielles | 3 | Empreinte identique `1cf4ec23306f3dba5139d83c09ea2d83` |
| Événements d'inscription | 5 | Empreinte identique `1cbb6a6a9d26b48c5048185b77cbc4d6` |
| Affectations d'élèves | 3 | Empreinte identique `945327e2cbde83041414d2e801d4ca89` |
| Demandes publiques | 6 | Écart historique : `7dfbabcac2f44d7101e68e9c458dfd13` au lieu de `ab90e387e329a162e7ed11d5acce5fb9` |

La dernière mise à jour et le dernier événement d'examen des demandes sont horodatés le 01/01/2027 à 18:18:24 UTC, avant la première passe locale de la recette. La cause n'est pas établie par cet audit agrégé ; aucune restauration ni modification de demande n'a été entreprise. Les appels SQL de cette recette sur le projet principal étaient exclusivement en lecture seule.

## Clôture et réserves

La non-régression automatisée transversale est validée : admissions et activation, pédagogie, évaluations, bulletins, emploi du temps, communication, administration, vie scolaire, finance et garde-fous de SCHOOLNET Général / R2.5 sont couverts selon les tests existants. La clôture technique de SG-11 reste acquise sur sa recette isolée antérieure. Les étapes humaines et les recettes fournisseur réelles différées au lancement ne sont pas présentées comme effectuées.

Le lot 6.C–6.E est techniquement clôturé dans les limites ci-dessus. La recette transversale n'ouvre pas le catalogue réglementaire, les communications familiales ou le candidat R2.5, ne déploie pas de migration et ne constitue pas une autorisation d'ouverture aux utilisateurs. Les contrôles HTTP nécessitant une instance Supabase Docker jetable et ceux impliquant une interaction humaine ne sont pas inclus dans ce compteur local.

Exécution reproductible, depuis la racine du dépôt avec l'historique Git complet et Node 24 :

```bash
mapfile -t suite < <( { grep -lE 'node:test' scripts/test-*.mjs; find scripts tests -name '*.test.mjs' -type f; } | sort -u)
node --experimental-strip-types --test --test-reporter=tap "${suite[@]}"
npm run lint
npm run build
```

Les recettes SQL du lot 6 doivent uniquement être jouées dans le bac à sable, jamais dans le projet principal. Préserver les configurations de déploiement, les migrations, les comptes et les inscriptions.
