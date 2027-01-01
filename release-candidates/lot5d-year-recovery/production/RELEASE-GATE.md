# Lot 5.D — Revue de livraison du 17 décembre 2026

**Brouillon de livraison, aucun SQL hébergé exécuté.** La branche existante
reste en brouillon. Le déploiement de production reste c2b5bb20 (READY).
Le registre central a deux inscriptions actives, année 2026-2027. Les
justificatifs présentent zéro référence et zéro objet dans le bucket privé
lors de la lecture; les autres buckets ne sont pas concernés. Les 157
fonctions nommées R2.5 restent inaccessibles aux trois rôles API contrôlés.

## Différences constatées sur Supabase hébergé

- PostgreSQL 17.6. Le connecteur est `postgres`, CREATEROLE/BYPASSRLS mais
  non superutilisateur. Le propriétaire de `auth.sessions` est
  `supabase_auth_admin`; celui de `storage.objects` est
  `supabase_storage_admin`. Le connecteur ne peut prendre aucun de ces rôles.
  Il a SELECT/UPDATE sur les sessions, mais pas le droit de donner USAGE sur
  auth ou UPDATE sur les sessions à un nouveau rôle.
- Le schéma public accorde USAGE à PUBLIC. 31 fonctions SECURITY DEFINER
  publiques ont EXECUTE à PUBLIC. Pas d'EXECUTE public dans schoolnet_private.
  Un compte DB neuf ne peut pas être considéré comme isolé sans traiter ce
  droit implicite de schéma.
- Aucun changement de propriétaire ou de droits sur Auth/Storage gérés pour
  contourner le problème; une voie Supabase officiellement autorisée pour
  installer les politiques Storage restrictives est un prérequis.
- La connexion du runtime Vercel n'a pas été effectuée : le login dédié n'existe
  pas encore et aucun secret n'a été récupéré ni écrit. Le mode session
  Supavisor IPv4 nécessite le **host exact** de la boîte Connect, un rôle
  qualifié par le project-ref et le bon certificat CA. Ne pas déduire le
  numéro de cluster depuis la région. Vercel actuellement iad1, Supabase
  eu-west-1. Qualifier la latence et TLS hostname verification après
  provisionnement et sans mutation d'inscription.

## Livraison ordonnée, avec points d'arrêt

1. Vérifier le backup PostgreSQL et sa restauration, et inventorier/sauvegarder
   les objets Storage séparément; ne pas supposer que le backup SQL les contient.
   Rejouer 00-hosted-readonly.sql. Conserver les ACL et politiques actuelles.
2. Sur le commit main exact, préparer le delta UI testé et la passerelle hors
   activation. Installer la version pg épinglée avec son lock issu de la
   recette du vrai main. La suppression de documents dans l'ancienne UI doit
   être suspendue **avant** la pose du bouclier Storage pour éviter une
   suppression de métadonnée après une suppression binaire filtrée.
   Aucun mandat et aucune écriture; envoyer la nouvelle UI désactivée seulement
   après autorisation de livraison.
3. Une fois accord SQL spécifique, appliquer 01-application-DORMANT.sql. Le
   script exige une autorisation de transaction explicite, un opérateur
   non-super compatible, et des objets absents. Le login reste NOLOGIN, aucun
   mandat/aucun reçu. Les contrôles Auth sont des fonctions applicatives
   privées, et aucun DDL ne touche les tables gérées Auth.
4. Appliquer 02-storage-policies-OWNER-ONLY.sql **par la voie supportée du
   propriétaire Storage**, avec accord spécifique. Si cette voie est
   indisponible, arrêter; ne pas modifier les propriétaires, n'accorder aucun
   rôle géré à postgres ni à la passerelle. Ne pas substituer des policies
   permissives aux restrictives.
5. Revoir et autoriser séparément 03-gateway-isolation-REVIEW-SEPARATELY.sql :
   il préserve l'accès public effectif des rôles existants (hors nouveaux
   rôles système), puis supprime son héritage implicite pour les nouveaux
   rôles. Ce changement de privilège de schéma a une portée transversale et
   nécessite une revue de régression multi-modules, y compris nouvelles
   intégrations et rôles futurs. Ne pas l'appliquer sans cette revue.
6. Exécuter 04-dormant-verification.sql. Contrôler le domaine hébergé, la
   stabilité des anciennes API, les verrous et les ACL, les permissions
   Storage par rôle, et la connexion TLS via le compte dédié quand sa création
   est séparément autorisée. Ne mettre ni DSN ni clé secrète dans GitHub.
   Déployer le serveur Vercel avec flag désactivé et UI sans confirmation.
7. Identifier et confirmer la date réelle, le compte central et le dossier.
   Autoriser le gel séparément avec le mandat initial désactivé; il refuse les
   nouveaux dépôts et les changements de référence. Attendre au moins
   deux heures et attester l'absence de dépôts signés antérieurs encore en
   cours, contrôler objets et références. Le délai n'est pas une preuve
   suffisante à lui seul. Le gate refuse les politiques absentes et le login
   non isolé. Ouvrir ensuite le mandat pour une seule reprise après accord
   final sur la date et le dossier.
8. Après reçu : vérifier compte d'inscriptions, ancienne affectation et
   historique, classe cible, fichiers, autres dossiers et R2.5. Fermer mandat
   et flag serveur; désactiver le login si le pilote est terminé. Ne jamais
   supprimer un reçu ou un dossier historique pour annuler. Si un incident
   intervient avant confirmation, fermer le chemin d'écriture et escalader.

Documentation : https://supabase.com/docs/guides/database/connecting-to-postgres
https://supabase.com/docs/guides/platform/backups
https://supabase.com/docs/guides/storage/uploads/faq
