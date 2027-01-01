# SCHOOLNET Général — SG-6 : offres et abonnements

Le Super Administrateur dispose de « Offres et abonnements » dans son menu. L'onglet Offres réutilise l'éditeur du site public ; l'onglet Abonnements tient un registre administratif distinct des inscriptions scolaires et des finances propres aux établissements.

## Propositions commerciales

| Modèle | Base de travail en FCFA | Périmètre |
| --- | --- | --- |
| Découverte | Gratuit | Ressources publiques |
| Apprenant Essentiel | 5 000 / mois | Un apprenant, contenus et activités affectés |
| Classe accompagnée | 10 000 / mois | Un apprenant, enseignants et directs selon le planning confirmé |
| Famille accompagnée | 25 000 / mois | Jusqu'à trois enfants rattachés à un même parent |
| Établissement | Sur devis | Offre partenaire à convenir |

Ces montants sont des propositions internes, pas une étude de rentabilité ni des engagements tarifaires publiés. Ils doivent être ajustés aux coûts réels d'enseignement, de vidéo et d'assistance. Le Super Administrateur peut modifier nom, montant, devise, libellé de période, durée de 1 à 12 mois, public visé, limite familiale de 1 à 10 enfants, avantages, bouton, ordre, recommandation et visibilité. Les nouveaux modèles s'ouvrent en brouillon ; les offres existantes ne sont pas écrasées. Aucune publication commerciale automatique.

Un repérage exploratoire des tarifs publics francophones ivoiriens a été effectué : [Scholio — Tarifs](https://scholio.tech/tarifs). Les services et leurs coûts n'étant pas identiques, les montants proposés ci-dessus restent des hypothèses propres à SCHOOLNET.

## Registre des abonnements

- Offres publiées, chiffrées et classifiées « Apprenant libre » ou « Famille » uniquement. Les trois offres historiques gardent la classification « À préciser » tant que l'administrateur ne les a pas configurées.
- Seuls les apprenants libres effectivement inscrits et leurs parents rattachés sont éligibles. Aucun rattachement familial ni inscription scolaire n'est créé par ce module.
- Une période démarre à la date choisie ; sa date de fin est calculée en mois calendaires selon la durée de l'offre. Les limites de fin de mois suivent le calendrier PostgreSQL, avec borne de fin inclusive.
- Montant et contenu de l'offre figés pour chaque période. Changer le catalogue n'applique pas rétroactivement un nouveau prix. Le renouvellement préremplit une nouvelle période au tarif courant à vérifier.
- Préparation, activation administrative, suspension, reprise et annulation avec motif et contrôle de version. Pas de suppression du registre ni de ses événements. Une offre utilisée doit être masquée plutôt que supprimée.
- Aucun chevauchement de périodes non annulées pour un même bénéficiaire ; sérialisation des écritures et identifiant d'opération pour les reprises après erreur réseau.
- Registre paginé, réservé au Super Administrateur. Aucun accès direct aux deux tables privées ni API anonyme.

L'activation ne confirme pas un paiement : le module ne réalise ni encaissement, ni prélèvement, ni émission de reçu. Il ne filtre pas les fonctions pédagogiques par niveau d'offre et ne coupe pas automatiquement les cours à l'échéance. Les accès restent gouvernés par les admissions et affectations existantes. Ces limites doivent être prises en compte dans SG-7 avant l'ouverture commerciale.

## Qualification et préservation

36 contrôles SQL du cycle de vie, des rôles, des tarifs, des bénéficiaires, de l'idempotence et des brouillons, dans le bac à sable en transaction ROLLBACK. 26 tests TypeScript/Node ciblés (modèles d'offre, destinations de boutons, cours unifiés et interfaces V9-F.3). Compilation et lint vérifiés avant publication ; 12 avertissements de lint connus.

Recette SQL : BEGIN ; fixture `sg45_pedagogy_sandbox_fixture.sql` ; `sg6_pricing_sandbox_fixture.sql` ; migration SG-6 sans BEGIN/COMMIT ; `sg6_subscriptions_sandbox_tests.sql` ; ROLLBACK. Ne jamais exécuter ces fixtures en production.

Aucun abonnement, prix public, apprenant, paiement ou invitation fictif ne doit être créé en production pour la recette. Les empreintes du registre scolaire, de ses événements, de la liste des élèves par classe et des anciens champs du catalogue tarifaire sont comparées avant/après livraison. R2.5 et les circuits des établissements restent hors de cette modification.
