# SCHOOLNET V9 — Manuels utilisateurs publics

Édition du 2 janvier 2027. Cette livraison documentaire ne modifie ni les
données, ni les inscriptions, ni les affectations, ni les activations, ni les
droits d'accès aux modules scolaires.

- Rubrique publique `/guides`, lien dans les menus desktop/mobile, le pied de
  page et la page de connexion. Rubrique `/app/guides` commune aux cinq rôles
  connectés, sans élargir leurs autres permissions.
- Deux PDF autonomes servis par le même hébergement, consultables dans un
  nouvel onglet et téléchargeables ; pas de CMS ou de Storage requis.
- Les éditions Web sont des copies optimisées des deux PDF validés (25 et
  28 pages) ; texte de chaque page, nombre de pages, signets et nombre de
  liens internes vérifiés. Seules les illustrations raster sont recompressées.
- Empreintes SHA-256 : voir `tests/consolidation/user-guides.test.mjs`.
- Qualification locale : 4/4 contrôles ciblés, ESLint 0 erreur (12
  avertissements existants), compilation TypeScript/Vite réussie ; les deux
  PDF du dossier dist ont les empreintes attendues.

Aucune migration ni opération de données. Les originaux restent disponibles
dans les fichiers du projet. Les modifications de contenu des guides devront
conserver les liens, mettre à jour les couvertures, métadonnées et empreintes.
