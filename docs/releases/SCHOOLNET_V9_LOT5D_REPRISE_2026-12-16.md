# SCHOOLNET V9 · Lot 5.D · Reprise des inscriptions

**16 décembre 2026 · Simulation en lecture seule dans le brouillon de la PR 15**

L’écran commence par examiner les inscriptions encore actives hors de l’année courante. Pour une année déjà ouverte, il présente la reprise des dossiers de l’année précédente. Les commandes du passage vers l’année suivante restent alors hors de l’écran. Le registre des élèves, les affectations et le calendrier restent intacts.

## Cas de référence

Le relevé du 16 décembre fait apparaître une inscription active en 2025-2026 et une autre, pour un élève différent, en 2026-2027. Les deux inscriptions relèvent du registre historique. La classe officielle de 6e A du collège et son élève ont un circuit distinct. La présence d’un groupe du même nom ne permet aucun rapprochement.

Au premier relevé, le catalogue de 2026-2027 proposait deux classes de 6e et aucune division de 5e. Le test reproduit cette configuration avec des identifiants de substitution. Lors d’une promotion en 5e, la simulation signale la classe manquante. Aucun élève réel et aucun choix individuel ne sont inscrits dans le code.

## Parcours

1. Ouvrir le passage d’année avec le rôle d’administration centrale. Le compte de démonstration et les autres rôles ne chargent pas le registre.
2. Vérifier l’année source, l’année active et le nombre de dossiers à conserver. Si le registre est tronqué ou le calendrier incohérent, corriger le problème de lecture avant de poursuivre.
3. Examiner chaque dossier en attente. La simulation distingue la poursuite au niveau supérieur, le redoublement et le départ. Le classement des niveaux dans le catalogue fournit une suggestion pédagogique à confirmer.
4. Pour la poursuite ou le redoublement, choisir explicitement la classe. Une seule classe disponible ne vaut pas validation. Une classe d’établissement ou une classe d’une autre année ne peut pas être sélectionnée.
5. Vérifier le bilan. Tous les dossiers doivent être complets pour afficher la projection. Actualiser, quitter ou changer de compte efface les choix. Il n’existe aucune commande d’enregistrement dans la reprise.

## Vérifications

La lecture utilise trois projections du catalogue et la fonction existante de consultation des inscriptions. Le total exact de chaque réponse est comparé au nombre de lignes reçues. Ces lectures restent soumises aux droits du compte et ne constituent pas un instantané transactionnel. Un dossier déjà présent la même année pour le même élève impose un rapprochement, quel que soit son statut. Un autre élève déjà inscrit est conservé.

Sous Node 24, la commande ciblée est `node --test scripts/test-schoolnet-lot5d-year-recovery.mjs`. Les 45 tests de reprise et les 297 tests hors production A à N ont réussi sur le code de travail. Les essais de projection n’exécutent aucune requête SQL, aucune écriture et aucun service distant. La répétition d'une simulation stable ne prouve pas encore l’idempotence d’une écriture en base.

## Intégration sélective

La branche de la PR 15 provient d’un ancien état du produit. La livraison ciblée est distincte de la fusion de cette branche entière. La base vérifiée de la version en ligne est `c2b5bb20f0cf7846277adda61ce1a75b5006fb99`.

Sur une copie isolée de cette base, reprendre les fichiers suivants de la présente révision.

- `src/features/enrollments/lib/schoolYearRecovery.ts`
- `src/features/enrollments/lib/schoolYearRecoveryApi.ts`
- `src/features/enrollments/components/YearRecoveryPanel.tsx`
- `scripts/test-schoolnet-lot5d-year-recovery.mjs`

L’adaptation de la page pour cette base se trouve dans `release-candidates/lot5d-year-recovery/AdminYearRollover.main.patch`. Elle vise le fichier d’origine de la page de la version en ligne, empreinte Git `70cee815e2188260dd3a26d3c94322e86d94bcde`. Le contrôle de l’application de ce correctif et les mêmes 45 tests ont réussi sur une copie isolée. Si la base change, réexaminer le diff, contrôler les types et le rendu, puis vérifier les deux parcours avec leurs rôles avant une livraison.

## Suite technique

Une transaction côté serveur devra relire le calendrier et les dossiers sous verrou, vérifier l’habilitation et les décisions, refuser les changements concurrents et conserver les dossiers sans rapport avec le passage. Elle devra traiter séparément l’affectation historique et le dossier officiel du collège, conserver les événements passés et fournir un reçu stable lors d’une répétition. Tester notamment un conflit de classe, une double soumission et une interruption avant validation dans une base isolée.

Aucune migration, nouvelle autorisation, activation de R2.5, bascule d’année ou modification de dossier dans cette livraison. La procédure de novembre qui bascule l’année ne convient pas à la reprise d’une année déjà active.
