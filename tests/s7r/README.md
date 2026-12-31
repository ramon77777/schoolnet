# 7.R — registre financier réel
- Migration: 20261231045037_schoolnet_v9_s7r_finance_real_locked.sql.
- Les registres 7.A–7.F TEST et 7.R REAL sont indépendants. Aucune reprise de données TEST.
- Routes réservées au responsable réel : /app/school/finance-real/{tariffs,claims,payments,control}. La navigation réelle n'ouvre pas le registre : le serveur exige un périmètre école/année activé, une référence d'approbation, un signataire et une session/membre valide.
- Aucun périmètre activé ni barème réel créé. L'ouverture effective nécessite les frais officiels et une autorisation métier distincte. Aucun paiement en ligne ou transfert de fonds.
- Reçu interne REC-REAL indépendant, à signer manuellement, sans valeur fiscale. Les contre-écritures préservent les traces, ne déclenchent pas un remboursement.
- Recette : 31 contrôles SQL de fermeture, 11 groupes intégrés avec simulation limitée aux fonctions de recette et tables temporaires, puis rollback et nettoyage. Aucune modification d'Auth ou des inscriptions. 37 tests de mode et 220 contrôles hérités (4 assertions statiques adaptées au routage explicite), compilation et lint ciblé réussis.
- Les scripts SQL sont exclusivement destinés au bac à sable isolé, jamais à la production. Ils supposent que la migration a été installée uniquement dans le bac à sable; locked-sandbox.sql doit être entouré de BEGIN / ROLLBACK. Le circuit utilise uniquement des tables temporaires et annule les substitutions de fonctions. Nettoyer ensuite les seuls schémas de recette. Ne jamais exécuter le circuit avec une inscription officielle ou un périmètre réel.
- L'authentification effective avec un responsable autorisé en mode réel restera à recetter lors de l'ouverture métier; les fonctions d'accès sans scope ont été vérifiées.
- Test frontend: node --test tests/s7r/finance-mode.test.mjs.
