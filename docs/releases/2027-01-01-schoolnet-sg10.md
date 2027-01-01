# SCHOOLNET Général — SG-10 : modalités et conservation proposées

## Contenu livré

Propositions de paiement mensuel anticipé par Mobile Money ou virement, renouvellement confirmé, annulation avant démarrage avec remboursement intégral, prorata des jours non commencés pendant une période, incidents et objectifs de réponse et de remboursement. Le texte maintient la priorité des droits impératifs. Aucun numéro, compte ou lien de paiement fictif n’est ajouté.

La confidentialité distingue demandes non abouties (6 mois), revue des comptes inactifs (24 mois), activité pédagogique non officielle (24 mois), messages courants (12 mois), journaux sous maîtrise SCHOOLNET (90 jours), rotation future des sauvegardes (30 jours) et pièces comptables réelles (repère de 10 ans à confirmer). Les inscriptions, événements, bulletins et archives scolaires officielles sont hors du barème général. Les durées sont explicitement des cibles proposées, à valider avant application.

L’onglet **Site public → Modalités et conservation** réutilise `AdminPublicPagesEditor` avec un filtre limité aux deux pages concernées. La vue complète Pages est conservée. Les textes ne sont pas dupliqués dans une nouvelle table. Un lien de l’écran de préparation ouvre cet onglet. Les champs de texte sont nommés pour leur accessibilité et affichent un espace d’édition plus grand dans cette vue.

## Installation et portée

`content/schoolnet-operating-policies-sg10.json` contient les copies attendues et proposées de quatre pages existantes : règles d’utilisation, confidentialité, aide et tarifs. Le générateur `scripts/prepare-schoolnet-sg10-policies.mjs` réutilise le mécanisme transactionnel SG-9 avec des listes d’offres et de brouillons vides. Le résultat est `supabase/seeds/sg10_operating_policies.sql`. Aucun schéma ni droit permanent n’est modifié.

Le seed ne met à jour que les textes des quatre pages, en conservant leur visibilité. Il refuse une modification concurrente de texte et annule toute la transaction. Une réexécution sur le contenu déjà installé ne modifie aucune ligne. Les offres et les coordonnées d’exemple sont conservées. Les fixtures de tests restent exclusivement dans le bac à sable et se terminent par ROLLBACK.

Cette livraison ne réalise aucun encaissement, prélèvement, remboursement, fermeture de compte, archivage, anonymisation ou effacement. Elle ne modifie ni inscriptions, événements, affectations, demandes, périodes d’abonnement ni périmètres R2.5. L’adresse et les contacts restent différés. Les engagements commerciaux définitifs, leur exécution et la conformité ne sont pas déclarés validés par la publication de ces propositions.

## Vérifications

| Contrôle | Résultat |
| --- | --- |
| Propositions, limites, périmètre d’édition et reproductibilité | 4 nouveaux tests réussis |
| Non-régression SG-6 à SG-9 | 18 tests réussis |
| Seed, préservation, visibilité publique et reprise après conflit | 12 contrôles SQL réussis puis ROLLBACK |
| TypeScript et Vite | Compilation réussie |
| Lint | 0 erreur ; 12 avertissements préexistants |

```sh
node --experimental-strip-types scripts/prepare-schoolnet-sg10-policies.mjs > supabase/seeds/sg10_operating_policies.sql
node --experimental-strip-types tests/sg10/compose-sandbox.mjs > /tmp/schoolnet-sg10-sandbox.sql
node --experimental-strip-types --test tests/sg10/policies.test.mjs tests/sg9/content.test.mjs tests/sg8/public-information.test.mjs tests/sg6/offers.test.mjs tests/sg7/course-memberships.test.mjs
npm run lint
npm run build
```

`supabase/verification/sg10_operating_policies_readonly.sql` contrôle les textes et les empreintes de préservation. Références avant livraison : inscriptions 3 / `2dfbaba043417c502df58ac232eabb37`, événements 5 / `17f7d92ec04d23c0b5f2a01ca035b44a`, affectations `e5cb66c87f33ac6a871746fe2bb2cd1a`, demandes `663599f0b06f8ddc3d2744c44ff5686a`, offres `5e4c1285348ecc09f55d9efa99b50970`, abonnements `d41d8cd98f00b204e9800998ecf8427e`, coordonnées `c0e11b55aac03fcfc17f7c9500fe67ba`.

Le détail des propositions et des références est dans `docs/operations/schoolnet-operating-policies.md`.
