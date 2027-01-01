-- SG-8: CMS content only; no schema, permission or enrollment changes.
-- Existing administrator content and configured contacts are preserved on replay.
BEGIN;
INSERT INTO public.public_pages (slug,nav_title,eyebrow,title,intro,body,is_visible)
VALUES
($sg8$aide-inscription$sg8$,$sg8$Aide à l’inscription$sg8$,$sg8$Bien démarrer$sg8$,$sg8$S’inscrire et rejoindre sa classe$sg8$,$sg8$Le formulaire public transmet une demande à SCHOOLNET. L’administration vérifie le dossier avant de confirmer les comptes et les accès.$sg8$,$sg8$## Qui peut envoyer une demande ?
Un parent ou tuteur habilité peut demander l’inscription d’un apprenant ou un accès parent. Choisissez le type de demande correspondant à votre besoin. Si un compte existe déjà, utilisez la connexion ou la récupération du mot de passe pour éviter les doublons.

## Quelles informations préparer ?
Renseignez l’identité de l’apprenant, son niveau et les coordonnées demandées du parent ou tuteur. Les champs facultatifs peuvent rester vides. N’ajoutez pas de document d’identité, de mot de passe ou d’information médicale dans le message libre.

## L’apprenant n’a pas d’adresse e-mail
Son adresse personnelle est facultative sur la demande. L’administration peut préparer un accès adapté après vérification. Le parent ou tuteur doit renseigner une adresse e-mail personnelle accessible afin de recevoir les instructions autorisées.

## Après l’envoi
Un message à l’écran confirme la réception. L’administration examine la demande et organise, si elle est acceptée, la création ou le rattachement des comptes. L’envoi du formulaire ne garantit ni une admission immédiate ni une place dans une classe. Ne transmettez jamais un code d’activation à une autre personne.

## Comment les classes sont-elles organisées ?
Les apprenants inscrits directement à SCHOOLNET, hors établissement partenaire, rejoignent des classes libres selon leur niveau, les matières proposées et les places disponibles. Le terme « libre » décrit ce mode d’inscription : il ne signifie pas que toutes les prestations sont gratuites. Le planning et les accès pédagogiques sont confirmés par l’administration.

## Offres et abonnements
Consultez les tarifs publics et demandez confirmation du contenu de l’offre, du prix et des modalités avant tout paiement. Les propositions peuvent être ajustées par SCHOOLNET. Un abonnement enregistré suit une période convenue ; il ne constitue pas, à lui seul, une preuve de paiement.

## Besoin d’aide ?
Consultez la page Contact pour les moyens de joindre SCHOOLNET. Les coordonnées portant la mention « exemple » ne sont pas opérationnelles. Si vous êtes déjà connecté, vous pouvez utiliser la messagerie disponible dans votre espace pour joindre votre interlocuteur habilité.$sg8$,true),
($sg8$confidentialite$sg8$,$sg8$Confidentialité$sg8$,$sg8$Vos informations$sg8$,$sg8$Confidentialité et données personnelles$sg8$,$sg8$Informations en préparation pour l’ouverture générale. L’identité juridique de l’exploitant, les contacts officiels, les durées de conservation et les modalités détaillées des prestataires restent à compléter et à valider par SCHOOLNET.$sg8$,$sg8$## Pourquoi SCHOOLNET utilise ces informations
Les informations du formulaire servent à examiner la demande, identifier l’apprenant et le parent ou tuteur, vérifier les rattachements, préparer les comptes autorisés et organiser l’accès aux services. L’espace connecté utilise ensuite les données nécessaires au suivi pédagogique et administratif des utilisateurs habilités.

## Informations concernées
Selon le parcours : identité et niveau de l’apprenant, genre lorsqu’il est demandé, nom et qualité du parent ou tuteur, coordonnées de contact et message facultatif. Après admission, le service peut traiter les affectations de classe, travaux remis, évaluations, résultats, échanges et informations administratives des abonnements. Les services techniques traitent aussi des informations de connexion et de sécurité. Ne communiquez pas d’informations sans lien avec votre demande.

## Personnes pouvant consulter les données
Les demandes sont examinées par l’administration habilitée. Les accès connectés dépendent du rôle et des affectations : un parent accède aux informations autorisées des enfants qui lui sont rattachés ; les enseignants interviennent dans leur périmètre pédagogique ; les responsables habilités assurent le suivi administratif. Ces données ne sont pas destinées à la bibliothèque ou aux pages publiques.

## Services techniques et séances vidéo
Le service utilise Vercel pour l’application, Supabase pour les comptes, la base et les documents, Cloudflare Turnstile contre les demandes automatisées et Daily pour les séances vidéo. Ces prestataires peuvent traiter les informations techniques nécessaires au service utilisé. La liste complète des traitements, leurs localisations, les garanties contractuelles et les éventuels transferts internationaux doivent être précisés avant l’ouverture générale. La caméra et le microphone dépendent de vos autorisations dans le navigateur.

## Connexion et stockage dans le navigateur
Un stockage local maintient la session de connexion. Le contrôle antirobot peut traiter des informations techniques du navigateur. Sur un appareil partagé, déconnectez-vous après utilisation et ne mémorisez pas vos accès. Consultez les réglages du navigateur pour gérer le stockage local et les permissions caméra ou microphone.

## Conservation et demandes relatives aux données
Les durées par catégorie de données, les règles d’archivage et la procédure de suppression doivent être arrêtées et publiées avant l’ouverture générale. Aucune purge des dossiers n’est déclenchée par la publication de cette page. Vous pouvez demander des informations sur les traitements, l’accès ou la rectification de vos données, et exercer les autres droits applicables auprès du responsable du traitement. Une vérification d’identité et du lien avec l’enfant peut être nécessaire.

## Responsable et contact à compléter
L’administration SCHOOLNET doit renseigner l’identité juridique et l’adresse de l’exploitant, le contact pour les demandes relatives aux données et la procédure de traitement de ces demandes. Les coordonnées d’exemple de la page Contact ne permettent pas d’exercer ces droits : elles seront remplacées avant le lancement général. Cette version de préparation ne vaut pas validation de conformité ni accomplissement des formalités requises.$sg8$,true),
($sg8$conditions-utilisation$sg8$,$sg8$Règles d’utilisation$sg8$,$sg8$Utiliser SCHOOLNET$sg8$,$sg8$Règles d’utilisation de SCHOOLNET$sg8$,$sg8$Version de préparation présentant le fonctionnement actuel. Les informations sur l’exploitant et les conditions commerciales définitives doivent être complétées et validées avant l’ouverture générale.$sg8$,$sg8$## Accéder à la plateforme
Les contenus publics sont accessibles depuis la vitrine. Les espaces apprenant, parent, enseignant et administration nécessitent un compte autorisé. Une demande publique ne crée pas automatiquement une inscription, une classe ou un accès à tous les cours. Les services disponibles dépendent des affectations confirmées.

## Comptes et mineurs
Le parent ou tuteur fournit des informations exactes et n’agit que pour les enfants qu’il est habilité à représenter. Chaque utilisateur conserve ses identifiants et codes d’activation confidentiels. Il signale les erreurs de rattachement ou les accès inhabituels à l’administration. Ne partagez pas votre compte.

## Échanges, ressources et séances
Respectez les personnes, les consignes pédagogiques et les droits sur les documents. Ne publiez pas de contenu illicite, humiliant ou sans autorisation. Ne diffusez pas de données personnelles, de copies d’élèves, de captures ou d’enregistrements d’autres participants sans autorisation appropriée. Les activités et corrections relèvent des personnes habilitées.

## Offres et paiements
Les tarifs affichés peuvent comprendre des offres gratuites, des montants à confirmer ou des prestations sur devis. Avant une souscription payante, SCHOOLNET doit confirmer le service, les bénéficiaires, les dates, le prix, le moyen de paiement ainsi que les conditions d’annulation ou de remboursement applicables. Le registre d’abonnements est un suivi administratif : son activation n’atteste pas un encaissement. Aucun paiement ne doit être envoyé à une coordonnée d’exemple.

## Disponibilité et accompagnement
Les cours et séances sont organisés selon le planning communiqué. En cas de problème de connexion ou de contenu, utilisez la messagerie de votre espace ou les coordonnées officielles de Contact une fois renseignées. Vérifiez vos propres accès, votre connexion et les permissions du navigateur. Ne transmettez jamais un mot de passe à l’assistance.

## Informations à finaliser
L’exploitant doit compléter son identité, les contacts officiels, les conditions commerciales et les procédures d’assistance avant l’ouverture générale. Ces règles d’information n’ajoutent pas une acceptation contractuelle automatique au formulaire d’inscription. Les dispositions définitives feront l’objet d’une validation distincte.$sg8$,true)
ON CONFLICT (slug) DO NOTHING;

UPDATE public.public_contact_items
SET value='assistance@schoolnet.example', href=NULL
WHERE item_key='email' AND item_type='email' AND lower(btrim(value)) IN ('','à renseigner') AND nullif(btrim(href),'') IS NULL;
UPDATE public.public_contact_items
SET value='+225 00 00 00 00 00', href=NULL
WHERE item_key='phone' AND item_type='phone' AND lower(btrim(value)) IN ('','à renseigner') AND nullif(btrim(href),'') IS NULL;

INSERT INTO public.public_footer_links (group_key,group_title,label,path,group_sort_order,link_sort_order,is_visible)
SELECT 'schoolnet','SchoolNet',v.label,v.path,20,v.ord,true
FROM (VALUES
 ('Aide à l’inscription','/aide-inscription',40),
 ('Confidentialité','/confidentialite',50),
 ('Règles d’utilisation','/conditions-utilisation',60)
) v(label,path,ord)
WHERE NOT EXISTS (SELECT 1 FROM public.public_footer_links f WHERE f.path=v.path);
COMMIT;
