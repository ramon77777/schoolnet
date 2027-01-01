# SCHOOLNET V9 — bilan actualisé et préparation opérationnelle

**Situation au 1er janvier 2027.** Préparation et recette uniquement.
Le propriétaire n'a autorisé ni fusion dans main, ni installation SQL en
production, ni changement des inscriptions, ni modification des
activations existantes. La clôture technique n'est pas une ouverture.

## A. État de référence du projet réel

- Vercel production READY et main au commit
  `72172c59921f904808460a4cb62aec3fdf639d2e`.
- PostgreSQL 17.6 géré, année active 2026-2027 ; 3 inscriptions, 5
  événements, 3 liens au registre de classe et une affectation officielle.
- Deux établissements de test actifs, dont un seul ayant une inscription
  officielle active et des responsables habilités. Aucun recrutement
  réel n'est requis pour la poursuite du développement.
- Production : le relevé des scopes **R2.5** et **S8** confirme un
  périmètre déjà activé pour le seul Collège Test Code Auto, 2026-2027
  (S8 REAL). Ce constat ne constitue ni une activation nouvelle ni une
  extension ; les périmètres restent tels quels.
- Finance 7 : un pilote TEST activé, avec un barème, une créance, un
  encaissement et un reçu TEST. Le grand livre REAL est vide, zéro
  périmètre et zéro opération financière réelle. Ne pas confondre les
  deux modes. S8 : aucun document et aucune demande à ce relevé.
- Vie scolaire : tables 6.A–E présentes, zéro version de politique
  disciplinaire, zéro permission de communication familiale.

## B. Lot 5.D — Registre et organisation

Audit des années en lecture seule :

| Année | Courante | Classes | Inscriptions actives |
| --- | --- | ---: | ---: |
| 2025-2026 | Non | 1 | 1 |
| 2026-2027 | Oui | 4 | 2 |
| 2027-2028 | Non | 0 | 0 |

Le dossier historique actif, dans une classe non classifiée, était
initialement terminé et a été réactivé le 5 novembre 2026. Il possède son
roster source mais aucune autre inscription du même apprenant ni
affectation officielle. Le motif de réactivation n'est pas établi par
l'historique de statuts ; ne pas clôturer automatiquement. Identité
nominative et identifiant du dossier non versionnés dans GitHub.
Le propriétaire devra confirmer la décision documentaire et la voie
administrative appropriée (si nécessaire reprise/ régularisation
individuelle avec conservation de l'identité, dates, liens et traces).
La bascule ne doit pas servir à corriger rétroactivement un dossier isolé.

Plan préparatoire 2027-2028 (aucune insertion) : ordre du catalogue réel
des 16 niveaux utilisé, 2 apprenants actifs en 2026-2027 dans deux
périmètres différents. Le script de lecture seule
`release-candidates/lot5d-annual-decisions/dormant/sql/00-catalog-and-class-plan-READONLY.sql`
est vérifié contre le catalogue principal.

| Périmètre | Classe proposée | Justification |
| --- | --- | --- |
| Collège Test Code Auto | 5e A | Promotion de 6e, décision locale requise |
| Collège Test Code Auto | 6e A | Redoublement possible, décision locale requise |
| Historique non classifié | 5e A | Promotion de 6e B ou maintien de 5e, revue centrale |
| Historique non classifié | 6e B | Redoublement possible, revue centrale |
| SCHOOLNET Général | 5e A | Option de succession du pilote vide, capacité proposée 3 |
| SCHOOLNET Général | 6e A | Continuité pilote, capacité proposée 3 |
| Historique non classifié | 4e A | Facultative, progression d'une classe source 5e actuellement vide |

Les quatre premières sont prioritaires pour laisser les deux options
aux dossiers actifs de l'année actuelle. Le pilote SG ne compte aucun
dossier ; la préparation future de ses groupes ne vaut ni admission ni
validation du passage. Le nombre et le nom sont des **propositions**,
à confirmer selon la demande et les règles métier avant création.
L'autre école de test (zéro responsable et zéro classe) n'est pas
provisionnée par défaut. Aucune affectation d'enseignant, matière,
calendrier, finance ou périmètre R2.5/S8 n'est reconduite automatiquement.

### Paquet de livraison dormante

Le package est dans `release-candidates/lot5d-annual-decisions/dormant/`.
Le catalogue réel confirme l'absence des tables de bascule, des permis de
bascule et des tables EXT-B/D ; il dispose des protections SG et du
déclencheur S4-E.1. Le paquet réutilise les quatre tables d'infrastructure
historique (dont le permis privé) et les quatre tables EXT-B/D, garde
constant false, seize fonctions privées, aucune permission client et
aucun login. Les scripts SANDBOX_ONLY restent inchangés et réservés à la
recette active.

Qualification du commit `81c309c29f324e506132abed89654aa06645c703` :
[6/6 jobs GitHub Actions réussis](https://github.com/ramon77777/schoolnet/actions/runs/53219615698), dont le rejeu intégral de la préproduction active et
[recette DDL/ACL et classe](https://github.com/ramon77777/schoolnet/actions/runs/53219615698/job/164806889861), **9/9 marqueurs**.
Refus de l'installation non autorisée et du doublon, 8 tables vides et
16 fonctions sans accès client ni droit de rôle supplémentaire, refus des
six points d'entrée même pour l'administrateur synthétique, conservation
des ACL et déclencheurs existants et de l'activation R2.5 sentinelle, plan
de classes vérifié et base détruite. Le premier run 53219504696 a
révélé la colonne `schoolnet_schools.name` manquante dans la fixture
minimale alors qu'elle existe en production. Correction ciblée de la
fixture et assertions JSON renforcées ; aucun changement du DDL dormant
ni du code de production. Les 1 255 tests locaux sont réussis.
Cette recette simule le propriétaire et les droits par défaut ; elle ne
constitue pas une installation testée sur Supabase géré.

Lecture finale du catalogue principal : empreintes intégralement
identiques pour inscriptions, événements, roster, affectations, classes,
années, fonctions/ACL contrôlées, R2.5 et epoch S4-E.1. Le candidat demeure
absent. Main et Vercel production inchangés.

**Point d'arrêt important :** l'ancienne RPC
`public.admin_set_current_school_year(uuid)` reste callable par le rôle
authentifié (contrôle interne admin) et modifie les deux drapeaux du
calendrier sans rapprochement des inscriptions. La livraison dormante
proposée ne la remplace pas. Ne pas utiliser cette RPC ni changer
directement l'année actuelle. Avant une bascule réelle : paquet séparé
pour verrouiller toutes les voies historiques, intégrer la garde SG
qualifiée et la passerelle sécurisée, réviser l'ACL des rôles gérés et les
interactions avec la reprise historique et les pièces justifiant celle-ci.
La sélection des années/classes ne confère aucune autorisation métier.

Preuves préalables : [préproduction EXT-A/B/C/D](SCHOOLNET_V9_LOT5D_PREPRODUCTION_2027-01-01.md)
1 000 dossiers fictifs, 20 lecteurs simultanés, 5/5 jobs et 9/9 contrôles
additionnels ; aucune perte/lecture partielle. Les archives de production
et leur restauration indépendante ne sont pas disponibles ici ; les
recettes synthétiques ne prouvent pas la récupération opérationnelle.

## C. Pilotage V9 : développement et exploitation séparés

Bilan fondé sur le dépôt, les procès-verbaux et les lectures de périmètre
ci-dessus, pas sur une nouvelle recette humaine intégrale. Les anciens
numéros de lots V8 restent conservés ; les états sont qualitatifs et
ne constituent pas un pourcentage global arbitraire.

| Circuit | Développement / recette | Reste avant exploitation élargie |
| --- | --- | --- |
| Socle 0–3 et S1–S3 — comptes, rôles, établissements, niveaux, classes, affectations | Existant livré et non-régression automatisée | Habiliter chaque établissement, former responsables, enseignants ; pas de comptes réels nécessaires pour clôture technique |
| S4-A/B/C — pilotage, cours, ressources, devoirs, évaluations, moyennes | Fonctionnalités et recettes antérieures validées | Catalogue programmes, matières, coefficients, affectations et calendriers de chaque périmètre |
| S4-D/G — assiduité, bulletins et publication, R2.5 | Recettes antérieures ; un périmètre R2.5 actif constaté | Évaluation métier, paramètres de calcul, signatures, visa, diffusion et périmètre autorisés ; aucune extension ici |
| S4-E.1/2/3/4, S4-F — emplois du temps, live, messagerie, annonces, administration locale | Circuits livrés selon PV antérieurs, recette intermodules automatisée | Créneaux et enseignants, essai vidéo réel, administration, modération, alertes et support ; couverture des fournisseurs réels distincte |
| Lot 5.A–C — dossiers, confidentialité, invitations/activation, liens parent | Existant livré, admissions SG vérifiées, recettes antérieures | Procédures organisationnelles et assistance de compte ; aucun dossier existant à modifier |
| Lot 5.D — reprise historique et passage annuel | Clôture technique isolée EXT-A–D, paquet dormant préparé ; non installé | Revue paquet, sauvegarde/restauration, résolution du dossier historique, préparation classes, garde calendrier/SG et authentification, GO distinct |
| Lot 6.A–E — observations, incidents, instruction, recours, communication | Technique installée et qualifiée (389 contrôles SQL isolés 6.C/D/E) | Règlement intérieur, catalogue, délégations, droits nominatifs et conservation ; politique familiale fermée |
| Lot 7 — scolarité et finances | 7.A/F et circuits TEST qualifiés, REAL installé et fermé | Approbation barèmes, signataire, règles comptables, périmètre REAL ; validation distincte avant tout encaissement réel |
| Lot 8 — attestations/documents | Document REAL autorisé sur le seul collège test/année active | Validation administrative des modèles, signataire, périmètre et traçabilité pour chaque établissement |
| SCHOOLNET Général SG-1 à SG-11 — admission libre, cours, parents, offres, site et pilote | SG-11 clôturé techniquement ; pilote 6e prêt sans apprenant, offres payantes en brouillon | Coordonnées et identité exploitant, tarifs/conditions, assistance, séance réelle puis ouverture graduée |
| Exploitation transversale | 1 255 contrôles Node au dernier cycle, intégration isolée | Restauration réelle indépendante, monitoring et procédures d'incident, recette utilisateur et fournisseurs, décision d'ouverture |

Sources internes : `2027-01-01-schoolnet-recette-transversale.md`,
`SCHOOLNET_V9_LOT5D_TECHNICAL_CLOSURE_2027-01-01.md`,
`schoolnet-v9-lot6-technical-release.md`,
`SCHOOLNET_V9_S8_DOCUMENTS_OPERATIONAL_2026-12-30.md`,
`2027-01-01-schoolnet-sg11.md`, `../operations/schoolnet-general-opening.md`
et les PV S4/R25, historique Git et relevés SQL en lecture seule.

## D. Ordre de mise en service recommandé

1. **P0 sécurité et récupération** : vérifier restauration indépendante de
   l'archive PostgreSQL et des objets Storage dans une cible isolée ;
   procédure d'incident, responsabilités, monitoring, TLS/ACL gérés,
   garde calendrier et paquet dormant uniquement sur accord séparé.
2. **P0 registre annuel** : décision documentée sur le dossier historique
   et validation des classes proposées. Ne pas basculer pour préparer
   l'exploitation actuelle 2026-2027 ; la future rentrée est une opération
   distincte et doit rester sans écriture tant que les conditions échouent.
3. **P1 exploitation pédagogique et administrative** : paramétrer
   établissements et exploitation des fonctions existantes ; tests sur
   utilisateurs fictifs jusqu'à la décision de lancement ; recette
   réelle graduée ensuite, sans réutiliser les anciennes inscriptions.
4. **P1 modules à approbation réglementaire/commerciale** : ouvrir
   uniquement les circuits 6.C/D/E, 7 REAL et S8 autorisés ; préparer
   l'identité, les conditions, les contacts et les offres SG. R2.5 et
   les périmètres déjà actifs restent inchangés.
5. **P2 ouverture contrôlée** : PV de décision, périmètre et effectifs
   autorisés, assistance, procédures de reprise, suivi des alertes.
   Recrutement réel et tests vidéo/fournisseurs à ce stade seulement.

**Pas de GO de mise en service générale en l'état.** Les développements
restants ne doivent pas être confondus avec des validations humaines,
réglementaires et opérationnelles. Aucun SQL d'écriture hébergé,
aucune fusion ni nouvelle activation dans cette préparation.
