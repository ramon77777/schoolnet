# SCHOOLNET Général — SG-9 : textes et offres de lancement

## Livraison

Cinq pages publiques sont relues et harmonisées : aide à l’inscription, confidentialité, règles d’utilisation, tarifs et contact. Le nom d’exploitation **SCHOOLNET** reprend la réponse explicite du propriétaire. L’adresse, les contacts officiels, les durées de conservation et les conditions commerciales restant à décider ne sont pas inventés. Les liens utiles des tarifs conduisent aux informations existantes.

Les trois formules chiffrées de SG-6 deviennent des brouillons réellement enregistrés dans `public_pricing_plans` : Apprenant Essentiel 5 000 FCFA, Classe accompagnée 10 000 FCFA, Famille accompagnée 25 000 FCFA, pour une période d’un mois ; limite d’un apprenant pour les deux premières et de trois enfants liés pour la formule familiale. Les prix et la visibilité restent modifiables par le Super Administrateur. Les trois offres publiques historiques gardent leurs identifiants, prix et visibilité. Leurs descriptions et destinations sont harmonisées ; aucune offre payante n’est publiée automatiquement.

Les cartes des modèles administratifs lisent les informations de l’offre enregistrée lorsqu’elle existe, afin qu’un prix ou un texte modifié par l’administrateur soit reflété dans cette vue. Les formules non encore enregistrées restent des modèles. Les cartes indiquent l’état public ou brouillon. L’écran de préparation compte séparément les offres visibles et les brouillons. L’éditeur et le registre d’abonnement existants sont réutilisés.

## Écriture contrôlée du contenu

Le dossier éditorial est `content/schoolnet-opening-sg9.json`. `scripts/prepare-schoolnet-sg9-content.mjs` réutilise les modèles d’offres pour générer `supabase/seeds/sg9_texts_offers.sql`. Ce script ne contacte aucun service.

Le seed exécuté en transaction ne modifie que les textes des pages et du catalogue, et ajoute les brouillons absents. Les textes attendus sont verrouillés et comparés avant modification. Une modification concurrente de texte annule l’intégralité de l’installation ; une nouvelle préparation doit alors intégrer cette modification. Une réexécution sur le contenu déjà installé est sans effet. Les brouillons déjà présents, y compris leurs modifications de prix et de visibilité, sont conservés. Aucun schéma, droit, trigger ou fonction permanente n’est créé ou modifié.

Les inscriptions, événements, affectations, demandes publiques, comptes, périodes d’abonnement et périmètres R2.5 ne sont pas modifiés. Les coordonnées d’exemple de SG-8 sont conservées. Aucun paiement, invitation ou notification n’est envoyé. La durée de conservation et l’effacement des données ne changent pas.

## Qualification

| Vérification | Résultat |
| --- | --- |
| Modèles, destinations, packet et reproductibilité du seed | 3 nouveaux tests réussis |
| Non-régression contacts, affichage des textes, offres SG-6 et catalogue SG-7 | 15 tests réussis |
| Installation, prix, périmètres, anonymes, reprise et conflits | 16 contrôles SQL réussis puis ROLLBACK |
| Non-régression du seed CMS SG-8 après mutualisation de la fixture | 13 contrôles SQL réussis puis ROLLBACK |
| TypeScript et Vite | Compilation réussie |
| Lint | 0 erreur ; 12 avertissements préexistants |

La fixture réutilise les trois tables CMS de SG-8 et la définition de la table tarifaire SG-6. La politique de lecture visible utilisée correspond à celle de production. Les tests vérifient que les prix des brouillons sont inaccessibles à `anon`, que les offres publiques gardent leurs prix, que les modifications administratives d’un brouillon sont préservées et qu’un conflit tardif annule les modifications précédentes de la transaction. Le script complet de fixture est réservé au bac à sable et se termine par ROLLBACK.

```sh
node --experimental-strip-types scripts/prepare-schoolnet-sg9-content.mjs > supabase/seeds/sg9_texts_offers.sql
node --experimental-strip-types tests/sg9/compose-sandbox.mjs > /tmp/schoolnet-sg9-sandbox.sql
node --experimental-strip-types --test tests/sg9/content.test.mjs tests/sg8/public-information.test.mjs tests/sg6/offers.test.mjs tests/sg7/course-memberships.test.mjs
npm run lint
npm run build
```

Le guide des formules et décisions commerciales est `docs/operations/schoolnet-general-offers.md`. La finalisation éditoriale et les brouillons chiffrés ne valent ni souscription ni décision d’ouverture générale. Les offres payantes attendent la validation de leur contenu, de leurs conditions et de leur prix total. Les informations de confidentialité restent à compléter et faire valider avant ouverture.

Contrôle avant/après : `supabase/verification/sg9_texts_offers_readonly.sql`. Références avant livraison : inscriptions 3 / `2dfbaba043417c502df58ac232eabb37`, événements 5 / `17f7d92ec04d23c0b5f2a01ca035b44a`, affectations `e5cb66c87f33ac6a871746fe2bb2cd1a`, demandes `663599f0b06f8ddc3d2744c44ff5686a`, abonnements `d41d8cd98f00b204e9800998ecf8427e`, coordonnées `c0e11b55aac03fcfc17f7c9500fe67ba`, identifiants/prix/devise/période/capacité/visibilité des trois offres historiques `5890b4cddf2b2d22af93e7764324d980`.
