# SCHOOLNET V8 — S4-D.1 / Présences officielles : installation réelle
01 décembre 2026. GO propriétaire reçu pour poursuivre sur Supabase principal.

- PR #75 consolidée avec la PR #74 au commit 75beeb557113f5d8a91906db15facb5a5acdee3d, sans fusion main. Catalogue général unique, matières locales et moyennes conservés.
- Interface school_admin /app/school/attendance, lecture seule des statistiques agrégées des classes officielles. Ajout du compteur des séances annulées et d'un état explicite lorsqu'aucune séance n'existe.
- Migration installée sur Supabase principal : 20261201083447_schoolnet_v8_s4d1_official_attendance_overview. Le fichier de migration est la copie exacte du candidat sécurisé exécuté. Ne pas réappliquer le candidat original ni le candidat sécurisé.
- Fonction privilégiée en schéma privé, wrapper public SECURITY INVOKER, EXECUTE limité au rôle authentifié, contrôle de l'identité, rôle et mandat actif non révoqué. Aucun accès nominatif, aucune modification des RLS V1.
- Contrôle transactionnel sur schéma réel avant installation : accès admin autorisé, séparation A/B, refus enseignant et absence UID, aucun accès anon, exclusion des six séances V1, agrégats sans données nominatives. Claims SQL simulés, pas une preuve de JWT réel navigateur. Transaction annulée.
- Postflight lecture seule : 6e A, 0 séance clôturée/en cours/annulée, 0 marquage présent/absent/retard. Six séances et six marquages historiques, 14 profils, deux liens de catalogue et un bulletin V1 préservés. Advisor sécurité : aucun finding identifié sur les fonctions nouvelles.
- Aucun enregistrement d'appel officiel créé ni transféré. S4-D.1 ne traite pas la saisie d'appel; l'origine des futurs appels et leur intégrité V2 doivent être confirmées avant l'exploitation des présences dans un bulletin. Programme/moyennes réelles encore à configurer; sauvegarde privée R2 restauration intégrale non démontrée.
- CI du nouveau commit et recette navigateur restantes. Déploiement Git Vercel désactivé sur la branche S4-D.1; pas de merge main ni déploiement demandé.
