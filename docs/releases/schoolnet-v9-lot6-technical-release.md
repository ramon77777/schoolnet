# Lot 6 — déploiement technique du 29 décembre 2026

- 6.C : instruction privée et collecte humaine. Aucun catalogue réglementaire, mesure ni délégation de décision initialisés. Les propositions, décisions et contestations liées à une décision restent bloquées tant que l'établissement ne possède pas de catalogue actif et de mandat documenté.
- 6.D : schéma et fonctions installés; interface familiale toujours fermée en production. Aucune permission de communication initialisée ni notification générée. Ne pas ouvrir l'interface ou approuver une permission sans validation documentée du règlement et des destinataires.
- 6.E : tableau de bord au périmètre du responsable local, rappels administratifs manuels, CSV agrégé. Aucune sanction automatique ni calcul de délai réglementaire.
- R2.5 et inscriptions : aucune modification. Aucun réglage Vercel, clé ou service Edge supplémentaire.
- Migration atomique 20261229171507, composée des cinq scripts déjà qualifiés en sandbox avec préconditions et vérifications ACL.
- Tests: `node --test scripts/qa-s6cde/*.test.mjs scripts/qa-s6b4/*.test.mjs`. Les scripts SQL de qa-s6cde/sql ne sont destinés **qu'au bac à sable**; exécuter chacun dans BEGIN/ROLLBACK et ne jamais les exécuter en production. Le test ACL 6.C.1 cible les deux fonctions propres à l'instruction pour rester compatible avec les sous-lots suivants.
- Avant activation réglementaire: règlement, catalogue par établissement/année, délégations et recours, conservation, autorisations nominatives et contenu communicable approuvés. Ne pas inventer de durées ou mandats.
