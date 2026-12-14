# SCHOOLNET V8 — R2.5-F.3-A — Recette de republication

Point de départ : 7f1757ac, qualification 49325564468 terminée à 13/13. C.3-C est techniquement qualifié, non livré.

Deux obstacles relevés par inspection : le worker PDF bloquait tout dossier ayant une ancienne publication terminale, même après retrait et approbation d'une nouvelle révision ; le parseur de liste opérateur rejetait deux bindings du même dossier. Le nouveau candidat SQL F3A remplace uniquement le worker par une clôture spécifique à la révision et maintient le refus des anciens circuits non terminés. Le parseur déduplique par dossier ET révision tout en conservant l'ordre strict des bindings. Les migrations et propositions précédentes sont inchangées.

La recette HTTP reprend les quatre scénarios déjà qualifiés (R1 vers R2, R2 vers R3, modes simplifié/avancé). Elle ajoute le PDF professionnel corrigé et ses octets privés, les refus avant PDF et avant visa, le circuit et la publication propres à la nouvelle révision, l'absence d'accès familial avant nouveaux droits, deux nouvelles autorisations nominatives, les vrais téléchargements, la conservation des anciens octets et quatorze ensembles de lignes historiques, puis le retrait explicite. Le compte de publication révoqué n'est pas réactivé : un nouvel acteur fictif est nommé dans le mode avancé.

Qualification à confirmer sur GitHub Actions. Exécution uniquement sur Supabase jetable en CI. Aucun GO SQL hébergé, activation R2.5, fusion ou déploiement. La recette navigateur (F.3-B à F.3-F) demeure distincte.
