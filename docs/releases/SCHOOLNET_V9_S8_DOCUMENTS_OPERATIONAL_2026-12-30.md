# SCHOOLNET V9 — Lot 8 : attestations de scolarité

Livraison opérationnelle approuvée le 30 décembre 2026. Le périmètre est **REAL**, pour le Collège Test Code Auto (SCH-000001), année 2026-2027, seul établissement avec une inscription officielle active lors du contrôle. Aucun périmètre TEST n'est activé. L'ouverture à de nouveaux établissements/années nécessite leur provisionnement explicite.

## Circuit
- Le responsable de l'établissement configure et approuve le modèle en indiquant la fonction du signataire et la référence de validation.
- Élève/parent habilité : demande basée sur l'inscription officielle existante. Le responsable instruit, délivre ou révoque.
- PDF archivé avec numéro ATT-SCOL, empreinte SHA-256 et code de vérification, réservé aux personnes habilitées. Signature et cachet humains requis ; pas de signature numérique. La vérification publique ne renvoie que l'état et le mode.
- Aucun modèle, demande, attestation ni inscription créé par la livraison.

## Qualification
- 53 assertions SQL passées en transaction annulée dans le bac à sable, y compris le chemin REAL : délivrance, numérotation, idempotence, archivage, révocation, contrôle des accès.
- 26 contrôles navigateur passés sur le candidat antérieur (périmètre de recette TEST). Lint ciblé et build production réussis sur le candidat final.
- Migration de production 20261230102152 : cinq tables privées protégées, huit RPC publics invoker dont un seul accessible anonymement, huit fonctions internes definer. Trois inscriptions et cinq événements d'inscription inchangés (comparaison d'empreintes avant/après).
- R2.5 et modules financiers/disciplinaires non modifiés.
- Migration de livraison gardée à l'identique avec ses préconditions spécifiques à l'inventaire de production ; pour une restauration à blanc ou une autre base, qualifier séparément les données et le provisionnement avant exécution. Ne pas supprimer les contrôles en production.
