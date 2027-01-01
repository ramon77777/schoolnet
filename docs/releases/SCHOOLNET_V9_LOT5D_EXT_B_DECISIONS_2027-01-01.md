# SCHOOLNET V9 — 5.D-EXT-B : décisions et confirmation annuelle

Candidat de développement **isolé**, basé sur EXT-A (simulation centrale). Ne pas installer en production, ne pas fusionner sans décision du propriétaire. La recette vise le circuit de préparation et de validation, pas la bascule de l'année.

## Réutilisation du projet réel

- Le registre annuel, les classes et niveaux existants sont les références : aucune deuxième inscription, aucun compte ni demande d'admission annuelle fictive.
- Le responsable d'établissement (rôle scolaire et mandat actuellement actif) propose la décision et la valide uniquement dans son établissement.
- Le Super Administrateur propose et approuve le registre historique et propose les décisions SG. La famille SG authentifiée confirme ou refuse la proposition par enfant ; le Super Administrateur documente la vérification et valide ensuite. Un retrait familial annule l'accord administratif ; une nouvelle proposition invalide les accords précédents.
- Le lien SG exige le profil parent, les deux représentations concordantes du lien (`parent_links` et `child_ids`), une résolution Lot 5.C vérifiée et un compte actif. Les comptes non confirmés ou liens non régularisés restent à rapprocher. Aucun élargissement automatique des droits.
- Les contrôles de calendrier, niveau, périmètre, capacité et rapprochement EXT-A sont rejoués côté serveur lors du contrôle global. Une décision n'est jamais une activation.

## Sécurité

Deux tables privées de préparation/audit dans un fichier `supabase/proposals/*SANDBOX_ONLY.sql` avec garde exacte de base jetable. RLS activée, aucune permission publique ni API de production. Chaque action est authentifiée par `auth.uid()`, autorisée selon le rôle *et* son périmètre actuel, versionnée et transactionnelle. Les événements conservent les versions successives et la note de vérification SG. Les notes ne sont pas renvoyées par le contrat de lecture. La famille ne voit que ses propres enfants SG et les propositions déjà établies. Les anciennes décisions dont les habilitations ont changé bloquent le contrôle global.

Le composant `ScopedAnnualDecisionsCandidate` et son adaptateur sont compilables mais non raccordés aux routes ni au client Supabase. Il n'existe aucune fonction de bascule. La qualification SQL emploie les vrais rôles PostgreSQL de recette et des identités/relations synthétiques ; le JWT/session GoTrue et le raccordement des interfaces du candidat ne constituent pas encore une recette authentifiée intégrale.

## Recette

20 nouveaux tests de contrat local réussis ; régression automatisée 1 246/1 246 sur 123 fichiers (les recettes nécessitant des services Auth/DB en CI sont exclues). Lint : 0 erreur et 12 avertissements préexistants ; compilation TypeScript et Vite réussie (avertissement préexistant sur la taille du bundle). Contrôles SQL EXT-B01 à EXT-B11 prévus dans le job jetable existant, non exécutés localement (aucun serveur PostgreSQL disponible). Les fixtures comprennent deux établissements, deux familles SG et le registre historique. Les données du registre et de ses dépendances sont comparées avant/après. Les droits de recette et les transactions sont annulés. La comparaison avant/après en lecture seule de la production confirme 3 inscriptions, 5 événements, 3 affectations, les mêmes empreintes et année active 2026-2027, et le périmètre / les ACL R2.5 inchangés ; le registre privé EXT-B est absent. La branche principale distante est restée au commit `72172c59921f904808460a4cb62aec3fdf639d2e`. La publication de la branche candidate et le lancement CI nécessitent une autorisation explicite ; **pas de clôture SQL avant les résultats réels**.

## Hors périmètre

Pas de notification réelle, nouvelle inscription, réinscription effective ni changement du calendrier, activation R2.5, migration SQL hébergée, lien familial créé, écrasement de dossier ou exécution financière/pédagogique. Ne pas confondre une préparation vérifiée dans un instantané avec l'autorisation de produire les écritures globales. Le transport authentifié, la recette visuelle, le contrat de transition SG sans intention de nouvelle admission, la bascule atomique (et sa restauration), ainsi que toute ouverture technique en production restent des étapes distinctes à autoriser.
