# SCHOOLNET V8 — S4-D.2 / Préparation des bulletins officiels

**30 novembre 2026 — proposition sur branche indépendante ; aucune migration de production, aucune publication.**

## Diagnostic confirmé
Le système de bulletins historique V1 utilise public.report_cards,
public.report_card_subjects, student_period_averages, student_period_rankings
et generate_report_card / publish_admin_report_card. Il ne doit **pas**
servir à générer un bulletin officiel V2.

Le moteur existant schoolnet_private.school_official_general_averages
connaît déjà les états prêt / incomplet / non configuré par élève,
en tenant compte des programmes approuvés, matières attendues,
coefficients, évaluations publiées et transferts. Il peut retourner des
données nominatives que cet écran de pilotage n'a pas à recevoir.

## Fonctionnement S4-D.2
Un responsable d'établissement habilité choisit école → année → classe
officielle → période. Les classes proviennent du module S2 existant,
**indépendamment des affectations enseignants** ; les périodes viennent de S4-C.3-A.

L'écran affiche uniquement le nombre de matières attendues, le nombre
d'élèves pris en compte par la prévisualisation et le total de résultats
prêts / incomplets / non configurés. Ces totaux sont produits
**côté serveur**, jamais en téléchargeant les notes ou noms des élèves.

La RPC candidate schoolnet_school_official_report_readiness est
SECURITY INVOKER, revalide le rôle school_admin, s'appuie sur la
RPC privée de calcul officiel et retourne un schéma fermé sans
studentId, studentName, averageOn20, classement ou note.

**Si le programme n'est pas approuvé :** le moteur peut retourner
state=not_configured et studentCount=0 sans compter les élèves ; ce zéro
**ne signifie pas** que la classe est vide. Aucune moyenne manquante
n'est remplacée par un zéro.

## Gardes
- canGenerate=false et canPublish=false dans la réponse RPC.
- Aucune génération, publication, PDF, décision, commentaire, rang,
  calcul React, ou écriture dans les tables V1/V2.
- Contrôles client et RLS existants ; refus serveur inter-établissements.
- Réponse masquée dès que l'utilisateur, l'école, la classe ou la période change.
- Si la RPC n'est pas installée, message explicite « activation SQL en attente ».
- SQL conservé en proposition sous
  supabase/proposals/s4d2_official_report_readiness_CANDIDATE_ONLY.sql,
  **non installé** sur le Supabase principal.

## Preuves attendues
Tests Node du contrat strict, CI lint/build et PostgreSQL 17
**jetable** écoles A/B, période étrangère, enseignant, responsable
révoqué, zéro publié valable dans la source fictive, absence de
renseignements individuels et conservation d'un bulletin V1 publié.

## Suites et limites
L'édition, le classement, la signature, le gel et la publication
officielle seront traités plus tard, après validation des règles et
du programme complet. La PR #74 reste bloquée sans SQL installé.
La PR #75 (présences) reste distincte ; ne pas les fusionner automatiquement.
Le chantier de restauration R2 reste en pause à la demande du propriétaire.
Workflow directeur : https://github.com/ramon77777/schoolnet/issues/39 .
