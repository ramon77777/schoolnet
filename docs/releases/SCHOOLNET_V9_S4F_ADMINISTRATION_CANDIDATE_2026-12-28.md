# SCHOOLNET V9 — S4-F : administration locale (candidat, 28/12/2026)

Base qualifiée : `f65afca9b2e73e1e44297c489c7c1f5cd9356772` (S4-E.4, PR #92). Aucune migration SQL, aucun nouveau service, aucune création/modification d’inscription, aucune activation de R2.5. L’interface locale exploite les tables et le catalogue S2-B déjà installés, sans nouveaux droits.

- Paramètres locaux : code, contact e-mail (non renseigné si absent), nombre de rattachements responsables actifs, années/niveaux du catalogue autorisé, états vides et actualisation. Les autres coordonnées ne sont pas présentes dans le schéma de référence.
- Journal : 20 événements récents, date/action traduite, export CSV minimal et revalidation avant export. Aucun ID d’acteur, cible, adresse d’élève ni secret exporté.
- Périmètre : filtre d’appartenance school_admin actif, RLS sur tables existantes, RPC catalogue avec contrôle côté serveur. Aucun repli vers les données V1. Rechargement sur focus/visibilité/60 s ; un contenu déjà rendu avant révocation peut persister jusqu’à revalidation.
- Tests : A/B par rejeu isolé des migrations canoniques S1/S2A/S2B ; interface navigateur avec fixtures sans production, contrats de S4-E.3/E.4, lint/build. Les contrôles de production sont en lecture seule.
- Limites : l’audit historique n’enregistre que les actions prévues à son installation, n’est pas un journal exhaustif des modules. La recette des rôles réels, l’évaluation des alertes de sécurité/performances et la reprise/rollback restent à consolider avant le PV M1 et l’approbation métier.
- Aucun merge avant qualification et autorisation de publication.
