# Lot 5.D — candidat de livraison dormante (V9)

**Revue seulement. Pas une migration, pas un GO hébergé, pas une activation.**
À ne pas placer dans `supabase/migrations` ; ne jamais lancer db push avec
ce paquet. Aucun déploiement Vercel, aucun secret et aucune passerelle
d'exécution ne sont inclus.

## Composants

- `sql/00-catalog-and-class-plan-READONLY.sql` : inventaire des années et
  des destinations possibles, par périmètre, niveau et établissement,
  sans identité d'apprenant, uniquement des SELECT.
- `build-dormant.py` : extrait l'infrastructure vide du moteur historique
  et les composants EXT-A/B/D déjà qualifiés, sans recopier un moteur
  parallèle. Produit `sql/01-application-DORMANT-REVIEW-ONLY.sql` de façon
  déterministe. Les tests actifs précédents demeurent inchangés.
- `01` : transaction DDL, refus avant un accord distinct et rôle
  propriétaire vérifié, huit tables vides avec RLS et aucune politique
  d'accès, seize fonctions privées. Les six fonctions d'entrée refusent
  toute exécution, même par un administrateur central ; le garde est
  constant false et ne dépend d'aucun GUC d'activation ou table modifiable.
  Les éventuels privilèges par défaut sont révoqués seulement sur cette
  liste exacte de nouveaux objets. Aucun login, aucun accès client,
  aucun GRANT, aucune modification des schémas ou ACL existants.
- Le paquet **n'installe pas** les déclencheurs de calendrier historiques,
  ne neutralise pas l'ancienne RPC de calendrier et ne modifie pas la
  garde d'admission SG. Aucun trigger sur les tables métier existantes.
  Les seuls triggers nouveaux sont sur les nouveaux journaux immuables.
  C'est volontaire : toute modification du calendrier et de SG représente
  une étape différente, à qualifier et autoriser séparément. Les
  références FK nécessaires prennent des verrous brefs sur les tables
  existantes ; planifier une fenêtre et vérifier les temps de blocage.
- Recette dédiée : `scripts/lot5d/dormant_annual_recipe_v9.sh`, base PG17
  jetable, sans secrets ou connexion externe ; les cinq jobs d'origine
  sont conservés. La condition d'installation est éprouvée en CI
  uniquement ; le rôle de propriétaire y est simulé (postgres
  superutilisateur local), pas celui de Supabase géré.

## Conditions d'une livraison hébergée future

1. Actualiser le préflight de lecture seule à partir du commit exact
   de main et de l'inventaire des propriétaires/droits effectifs, des
   colonnes, triggers, fonctions et dépendances. Vérifier quelle voie
   d'installation est permise par le Supabase géré. Conserver captures
   des ACL et empreintes, sauvegarde base **et Storage**, restauration
   isolée vérifiée. Aucune archive réelle dans GitHub.
2. Confirmer séparément la date, la version et le GO **dormant**. Intégrer
   uniquement le DDL approuvé ; confirmer absence d'objets conflictuels.
   Le contrôle d'autorisation du fichier exige le propriétaire postgres
   et une marque d'accord de livraison. Cette marque ne constitue pas
   un droit DB ni un mécanisme d'activation. Ne jamais retirer les gardes
   d'un fichier SANDBOX_ONLY.
3. Vérifier après DDL : tables vides, RLS, droits effectifs de tous les
   rôles, refus des six fonctions même en administration, empreintes des
   inscriptions/événements/affectations/années, des définitions SG/année,
   des ACL et périmètres R2.5, S4-E.1, et du déploiement existant. Arrêt si
   un écart. Pas de préparation de classes ou régularisation dans cette
   transaction.
4. Une future ouverture doit faire l'objet de son propre delta et recette :
   neutraliser l'ancienne RPC et protéger **toutes** les voies de bascule,
   réviser la garde SG sans l'affaiblir, garantir le contrôle auth.sessions
   et un canal opérateur de confiance, intégrer le transport/UI en mode
   fermé, revoir les privilèges effectifs des rôles gérés, vérifier la
   compatibilité du gel de reprise historique et du stockage des pièces,
   tester restauration, planifier les classes et résoudre le dossier
   historique. Aucun fichier de déverrouillage n'est fourni ici.

## Arrêt et retour arrière

Toute erreur DDL avant COMMIT annule la transaction ; ne pas rejouer des
fragments. En cas de problème après COMMIT, maintenir le garde constant
false et bloquer la livraison UI. Une suppression des seuls objets créés,
dans l'ordre inverse des dépendances et seulement après vérification
qu'ils sont entièrement vides et non référencés par des objets externes,
requiert un script et un accord dédiés. Ne jamais utiliser DROP CASCADE
sur un schéma, ni restaurer le projet principal pour un essai. La
reprise historique existante possède son propre dossier
`release-candidates/lot5d-year-recovery/production/RELEASE-GATE.md`.
