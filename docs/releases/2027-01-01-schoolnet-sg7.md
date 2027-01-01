# SCHOOLNET Général — SG-7 : recette intégrée et bilan d'ouverture

## Résultat technique

Les lectures parent du tableau de bord, des échéances et des résultats incluent les cours issus des inscriptions libres vérifiées. Les compteurs enseignant utilisent les mêmes affectations réelles. Une seule lecture bornée remplace les anciennes recherches limitées à course_enrollments, sans copie d'inscription. Le serveur vérifie chaque enfant rattaché et chaque cours affecté ; les listes ne peuvent pas élargir le rôle de l'appelant.

La correction et la publication d'une copie de classe libre vérifient aussi l'affectation actuelle de l'enseignant, y compris dans les anciennes RPC privilégiées. Un ancien auteur ne conserve pas le droit de corriger après désaffectation. Les protections existantes contre l'auto-attribution de notes par l'apprenant sont conservées.

Le contrôle visuel du site public a aussi révélé un lien automatique vers une adresse e-mail « À renseigner ». La page Contact reprend désormais la garde déjà présente dans l'éditeur administratif : une valeur vide ou « À renseigner » ne crée aucun lien de contact.

Migration installée : `20270101130416_schoolnet_sg7_family_course_catalog.sql`. Cette livraison ne modifie ni le périmètre R2.5, ni la tarification publique, ni la gestion des établissements.

## Recette et limites des preuves

| Vérification | Résultat |
| --- | --- |
| Admission, famille, capacité et inscription officielle | 34 contrôles SQL réussis |
| Chaîne SG-2/3 → SG-4/5 → SG-6 → suivi parent/correction | 37 contrôles SQL intégrés réussis |
| Total de la transaction intégrée | 71 contrôles réussis, puis ROLLBACK |
| Tests Node/TypeScript ciblés | 83 réussis |
| Transport vidéo et refus d'accès simulés | 23 scénarios réussis |
| Compilation TypeScript/Vite | Réussie |
| Lint | Aucune erreur ; 12 avertissements préexistants |

La transaction réutilise les définitions de production et les fixtures existantes. Elle couvre les rôles authentifiés parent, enseignant, élève et administrateur d'établissement, l'admission avec accès par e-mail ou sans e-mail déjà activé, l'isolation entre classes, les ressources publiques/masquées, les devoirs, la correction via les RPC existantes, la publication des notes et leur masquage avant publication, l'abonnement familial et son tarif figé, les révocations et réactivations. Elle programme une séance et valide un créneau sans appeler le fournisseur vidéo.

Les comptes de recette sont isolés dans le bac à sable. Aucun e-mail d'activation, SMS, compte ou inscription fictifs n'est créé en production. Les statuts d'activation sont préparés dans la fixture : cette recette ne constitue pas un nouvel essai de livraison d'e-mails. Le moteur PostgreSQL est testé avec les rôles applicatifs ; cela ne remplace pas une recette simultanée de plusieurs navigateurs ni un essai de charge.

Le contrôle de nettoyage a confirmé l'absence des comptes et tables temporaires après ROLLBACK. Les empreintes des trois inscriptions réelles, de leurs cinq événements et des affectations d'apprenants sont inchangées après installation.

## Rejouer

À la racine du dépôt :

```sh
node tests/sg7/compose-sandbox.mjs > /tmp/schoolnet-sg7-rollback.sql
node --experimental-strip-types --test tests/sg7/course-memberships.test.mjs
node tests/s4e2-live/video-integration.mjs
```

Exécuter le SQL généré uniquement sur schoolnet-auth-sandbox, dans son intégralité. Le script assemble les fixtures SG-2/3, SG-4/5 et SG-6 et toutes leurs migrations dans UNE transaction terminée par ROLLBACK. Les deux seuls ajustements de composition évitent la création en double de la clé primaire de class_students et de la politique familiale, déjà présentes dans le lot SG-2/3. Ne jamais utiliser cette fixture en production.

## Décision d'ouverture

La recette technique est validée dans le périmètre ci-dessus. L'ouverture générale et l'ouverture payante ne sont pas déclarées réalisées.

| Point opérationnel | État constaté / suite nécessaire |
| --- | --- |
| URL principale | Commit SG-7 `8630202518d8c3e8060fe234c0e9484fecae0152` prêt en production Vercel ; alias `schoolnet-snowy.vercel.app` vérifié |
| Demandes publiques | Parcours déjà disponible ; validation administrative conservée |
| Première classe libre avec admissions de production | Aucune classe libre actuellement ; aucune demande existante finalisée pour les tests |
| Offres payantes | Modèles proposés dans l'administration ; tarifs de départ non publiés automatiquement |
| Paiements et droits par formule | Suivi administratif seulement ; aucun encaissement ni retrait automatique d'accès à l'échéance |
| Assistance publique | E-mail, téléphone et adresse du site indiquent « À renseigner » ; coordonnées à fournir |
| Confidentialité et conditions d'utilisation | Aucune page correspondante dans le catalogue public actuel ; contenus à préparer et valider avant ouverture générale |
| Sauvegarde/restauration indépendante | Vérification précédemment reportée ; non démontrée par SG-7 |
| Capacité en charge et vidéo réelle | Recette ciblée et simulations ; pas de nouvelle qualification exhaustive de charge ni de séance réelle multiutilisateur |

Ces points d'exploitation ne doivent pas être confondus avec de nouveaux modules applicatifs. La suite doit porter sur les informations publiques, les modalités commerciales et une première utilisation accompagnée, avec autorisation des véritables admissions et préservation des dossiers existants.
