# SCHOOLNET V9 - Lot 5.D - Livraison contrôlée (NON AUTORISÉE)

Le candidat reste hors de `api/`; aucune commande de migration ou déploiement.
La base CI est jetable. Les scripts SQL comportent des gardes explicites qui
les rendent impropres à une installation hébergée, les logins sont des fixtures.

## Conditions de mise en service, dans cet ordre

1. Reprendre uniquement le delta testé sur le SHA de main c2b5bb20, jamais
   fusionner la branche complète sans revue. Vérifier la structure SQL réelle,
   les ACL et la version Storage. Installer le pilote pg avec fichier lock
   reproductible et compiler la vraie configuration Vercel. Revoir les rôles
   SQL de recette en utilisant des rôles dédiés NOLOGIN/NOBYPASSRLS côté
   propriétaire, un login de passerelle limité à EXECUTE sur la seule fonction,
   aucun GRANT API. Aucun mot de passe fixture ni contournement des gardes
   ne doit entrer en production. Le SQL déployable reste à adapter/requalifier.
2. Après accord SQL spécifique : sauvegarde vérifiée de la base ET des objets
   binaires, activation des protections Storage et de l'historique en premier,
   sans UI d'écriture ni mandat actif. Vérifier les politiques restrictives.
   En cas de problème désactiver le chemin d'écriture, ne pas supprimer l'historique.
3. Préparer le mandat central exact (source, élève, année source, ancienne
   classe, nouvelle année, décision, classe cible, date, acteur, échéance).
   L'insertion du mandat désactivé gèle le dossier pour les nouveaux dépôts
   et nouvelles URL signées. Les URL signées précédemment délivrées peuvent
   encore être utilisées deux heures et un dépôt lancé avant expiration peut
   finir après. Observer les opérations de Storage et s'assurer qu'aucun
   transfert autorisé antérieur ne reste en cours; vérifier les fichiers et
   références. Ne pas enregistrer drained_at tant que cette vérification
   n'est pas prouvée (minimum 2 heures après le gel). Une rotation/révocation
   des clés de signature serait une opération globale distincte à autoriser.
   Source : https://supabase.com/docs/guides/storage/uploads/faq
4. Installer la fonction Vercel avec pg épinglé, URL DB exacte, CA Supabase
   vérifiée et clé publique Auth serveur, jamais service_role. Vérifier
   accès réseau TLS et IPv6 du runtime vers la base directe; si indisponible,
   qualifier l'alternative Supavisor session avec utilisateur dédié au projet.
   Le test CI ne prouve ni le réseau Vercel ni le déploiement de cette fonction.
   Le flag serveur est faux par défaut et toute prévisualisation est bloquée.
5. Livrer la UI compatible avec le contrat existant; exposer confirmation
   uniquement au compte central autorisé, après lecture serveur du mandat.
   Déployer désactivé et vérifier les garde-fous. Tester autorisations et
   refus non destructifs sur le domaine hébergé.
6. Après accord explicite sur la date et une seule réinscription réelle,
   ouvrir le mandat et la passerelle, contrôler le premier reçu atomique,
   l'ancien dossier, le fichier historique et le lien de classe. Fermer le
   mandat et le flag serveur immédiatement. Ne pas supprimer les données.
   Vérifier les autres circuits et tous les verrous R2.5.

La CI n'emploie aucune donnée d'élève hébergée, ni clé de production.
