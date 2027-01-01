# SCHOOLNET Général — préparation de la décision d’ouverture

État au 1er janvier 2027 : **SCHOOLNET est en phase de développement**. Chaque module se clôture après son développement et ses tests sur des données fictives isolées, puis le travail passe au module suivant. Le propriétaire a confirmé que de véritables élèves ou établissements ne sont pas nécessaires à ces clôtures.

Ce document prépare l’exploitation future, après finalisation des modules. Les informations et essais opérationnels ci-dessous ne sont pas une demande immédiate de recrutement ni des conditions de poursuite du développement. L’ouverture générale et le lancement payant restent à décider à cette étape future. Les dossiers existants sont préservés.

Mise à jour SG-9 : le propriétaire a retenu **SCHOOLNET** comme nom d’exploitation. Cinq pages sont harmonisées et trois formules payantes sont enregistrées en brouillon. L’adresse reste à compléter. Voir `schoolnet-general-offers.md` pour les formules et les modalités proposées avant validation.

Complément SG-10 : modalités de paiement, d’annulation et durées de conservation proposées dans `schoolnet-operating-policies.md`, modifiables via l’onglet **Modalités et conservation** de l’administration du site public. Aucune suppression ni opération financière n’est activée.

Complément SG-11 : le propriétaire a validé les propositions SG-10 et choisi la 6e avec Yapi Bernard pour le pilote. La classe libre **6e A**, limitée à trois places et encore vide, et son cours de Français sont préparés sur l’environnement technique existant. Support masqué et quiz en brouillon ; aucun apprenant inscrit ni séance créée. **SG-11 est clôturé techniquement** ; voir `schoolnet-general-pilot-6e.md` pour les preuves de tests et la fiche d’exploitation différée.

## 1. Informations publiques et contacts

Dans **Site public → Pages**, relire l’aide, la confidentialité et les règles d’utilisation. Compléter l’identité juridique et l’adresse de l’exploitant, le responsable des traitements, la procédure pour les demandes relatives aux données, les durées de conservation par catégorie, les informations sur les prestataires et les transferts éventuels. Vérifier les formalités applicables auprès de l’autorité compétente. Consigner le nom du validateur, la date et les textes retenus.

Dans **Site public → Contact**, remplacer les deux exemples par des coordonnées opérationnelles. Vérifier la réception d’un message et le numéro avec l’équipe autorisée, puis contrôler le site public. Les exemples actuels n’envoient aucun message et ne sont pas un service d’assistance. L’adresse physique reste à renseigner ; aucune adresse fictive n’a été ajoutée.

## 2. Offre commerciale et organisation

Dans **Offres et abonnements**, adapter les propositions existantes au coût réel des cours et de la vidéo, aux matières, aux effectifs et aux disponibilités des enseignants. Valider le prix, la durée, les bénéficiaires, les moyens de paiement, les règles d’annulation et de remboursement avant de proposer une souscription payante. La création d’une période administrative n’est pas un encaissement. Ne pas présenter les offres de départ comme des tarifs automatiquement approuvés.

## 3. Sauvegarde et récupération

Les scripts existants se trouvent dans `scripts/private-backups/` ; ils ne sont pas remplacés par SG-8. `Schoolnet-V8-Backup-Principal.ps1`, `Schoolnet-R25-G3-Export-Compatible.ps1`, `Schoolnet-V8-Backup-Storage.ps1` et les scripts de vérification correspondants constituent les points d’entrée à relire selon l’environnement privé choisi. Le premier script vise un chemin Windows fixe ; ne pas l’exécuter sur cet atelier ni l’adapter à une autre cible sans vérifier ses gardes.

Prévoir une archive récente de la base, les objets Storage et leurs empreintes, la configuration et les éléments nécessaires à la récupération. Les exports compatibles doivent couvrir les schémas métier privés, les politiques, fonctions, déclencheurs et dépendances ; les éventuels secrets restent dans un coffre privé. Ne jamais versionner des archives réelles, des pièces d’élèves ou des secrets dans GitHub.

Restaurer dans une cible **isolée**, en évitant les envois, tâches planifiées et intégrations de production. Vérifier les lignes, relations, accès par rôle et octets des documents avant de conclure. Ne pas restaurer la production pour un test et ne pas écraser le bac à sable de travail existant avec une archive réelle. Consigner : archive et date, empreintes, cible isolée, résultats, durée observée et responsable. Définir ensuite la fréquence de sauvegarde et les objectifs de perte de données et de remise en service acceptables.

À ce stade, aucune restauration indépendante récente n’a été exécutée : les archives privées et la connexion PostgreSQL requises ne sont pas disponibles dans l’atelier. Les simulations de sauvegarde existantes et les recettes transactionnelles ne prouvent pas la récupération de la production.

## 4. Première classe après finalisation des modules

À organiser lors du lancement aux utilisateurs. En développement, la recette du module utilise les comptes fictifs du bac à sable ; elle est clôturée après réussite des tests, sans attendre ces participants réels.

Obtenir les nouvelles admissions explicitement autorisées, puis affecter une classe libre, les matières, enseignants et créneaux avec les écrans existants. Vérifier à effectif limité la réception des instructions d’activation, l’accès apprenant, le rattachement parent, une ressource, un devoir, une correction publiée et une séance vidéo à plusieurs participants. Vérifier aussi le retrait d’un accès de test autorisé. Une simulation vidéo ne remplace pas cette séance réelle.

Ne pas finaliser une demande existante, réinscrire ou déplacer un apprenant pour fabriquer cette recette. Consigner les personnes autorisées, les scénarios, le résultat et les actions correctives. Étendre progressivement l’effectif après validation du pilote et suivi des erreurs, délais et usages vidéo.

## 5. Décision

| Élément | Preuve à renseigner avant ouverture |
| --- | --- |
| Exploitant et textes publics | Identité complète, version relue, validateur et date |
| Assistance | E-mail et téléphone vérifiés, responsable du suivi |
| Offre commerciale | Tarifs et conditions approuvés, organisation des cours |
| Récupération | Archive récente, restauration isolée, résultat et durée |
| Pilote réel | Admissions autorisées et fiche de recette apprenant/parent/enseignant |
| Décision d’ouverture | Décideur, date, périmètre et effectif initial |

L’écran **Site public → Préparer l’ouverture** permet de retrouver les contenus à compléter. Il n’active aucune ouverture et ne remplace pas ces preuves d’exploitation.
