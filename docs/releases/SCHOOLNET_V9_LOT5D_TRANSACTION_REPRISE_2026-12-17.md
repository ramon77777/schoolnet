# SCHOOLNET V9 · Lot 5.D · Transaction de reprise isolée

Le 17 décembre 2026, le registre central présente une 5e A vide en 2026-2027. Deux dossiers administratifs distincts restent actifs, l'un en 6e A en 2025-2026 et l'autre en 6e B en 2026-2027. La 6e A du collège relève d'un autre circuit. La vérification du catalogue et des fonctions SQL a été effectuée en lecture seule. Aucune identité ou référence d'élève réelle n'est reproduite ici.

Le finaliseur de novembre vise une bascule d'année et refuse une cible déjà occupée. Le nouveau candidat traite une inscription à la fois dans l'année déjà active, après décision explicite, sans changer le calendrier. Il relit le rôle, l'identité, la classe d'origine, l'année et le dossier sous verrou. La réinscription requiert une date explicitement fournie et la classe admissible. Le redoublement doit rester au même niveau. Le départ clôture le dossier sans créer de nouvelle inscription. Toute affectation officielle ou concurrente liée à l'élève impose un rapprochement. Le statut historique, l'ancienne affectation et les événements existants restent conservés.

Les écritures sont atomiques : clôture, inscription, affectation, profil, événements des déclencheurs existants et reçu privé. Un reçu rejoué avec les mêmes paramètres est stable. Toute réutilisation incompatible ou une deuxième opération sur le même dossier est rejetée.

## Périmètre des essais

- Candidat sous `supabase/proposals/`, volontairement exécutable uniquement dans la base PostgreSQL jetable `schoolnet_lot5d_recovery_ci`.
- Fonction privée SECURITY INVOKER, aucun droit d'exécution aux rôles API. La recette utilise des claims de test dans PostgreSQL, sans prétendre vérifier un JWT réel.
- Fixture enrichie à partir du schéma observé. Identifiants de substitution, aucune donnée individuelle copiée. Les dates relatives ne sont adaptées que si la recette tourne hors de la fenêtre de l'année scolaire.
- 27 assertions SQL prévues dans une transaction annulée et une assertion de concurrence à deux connexions, sur une instance jetable dédiée. Les tests 45 de simulation restent indépendants.
- GitHub Actions sur la branche de travail existante uniquement. Aucune commande vers un projet Supabase hébergé, aucune installation de migration, aucune ouverture d'API, aucune fusion ni promotion Vercel.

Ce candidat ne constitue pas une migration de production. Avant livraison, vérifier le schéma intégral et les chemins d'écriture concurrents (RPC legacy, rôles directs et conservation des historiques), concevoir une passerelle Admin vérifiant les véritables sessions Auth, tester la préversion avec son environnement de recette et décider de la date effective de réinscription. Une séquence d'inscription peut avoir des valeurs sautées après rollback PostgreSQL, sans dossier ni numéro dupliqué.
