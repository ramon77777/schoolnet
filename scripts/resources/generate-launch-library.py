"""SCHOOLNET: six original, printable starter resources. Run from repo root."""
from pathlib import Path
from xml.sax.saxutils import escape
from reportlab.pdfgen import canvas
from reportlab.lib.pagesizes import A4
from reportlab.lib.colors import HexColor, white
from reportlab.lib.styles import ParagraphStyle
from reportlab.platypus import Paragraph
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'public/documents/bibliotheque'
OUT.mkdir(parents=True,exist_ok=True)
FONT=Path('/usr/share/fonts/truetype/dejavu')
for label,name in [('Body','DejaVuSans.ttf'),('Bold','DejaVuSans-Bold.ttf')]:
    pdfmetrics.registerFont(TTFont(label,str(FONT/name)))
pdfmetrics.registerFontFamily('Body',normal='Body',bold='Bold')
navy=HexColor('#16364C'); teal=HexColor('#087E79'); pale=HexColor('#EAF5F3'); text=HexColor('#243A47')
W,H=A4
styles={
 'title':ParagraphStyle('title',fontName='Bold',fontSize=23,leading=29,textColor=white),
 'lead':ParagraphStyle('lead',fontName='Body',fontSize=10.8,leading=15,textColor=white),
 'heading':ParagraphStyle('heading',fontName='Bold',fontSize=13.2,leading=18,textColor=teal),
 'body':ParagraphStyle('body',fontName='Body',fontSize=10.5,leading=15.4,textColor=text),
 'small':ParagraphStyle('small',fontName='Body',fontSize=9.6,leading=14,textColor=text),
}
# Two pages: learning/practice followed by self-correction or a usable planning template.
DATA=[
('revisions-mathematiques-cm2','CM2 • Mathématiques','Révisions de mathématiques','Nombres, fractions, mesures et résolution de problèmes.',[
 ('À retenir',['Pose les calculs en alignant unités, dizaines et centaines. Une fraction exprime une ou plusieurs parts égales. Pour convertir des mètres en centimètres, multiplie par 100.']),
 ('Exemple guidé',['Un lot de 6 cahiers coûte 1 500 FCFA. Prix d’un cahier : 1 500 ÷ 6 = 250 FCFA. Pour 4 cahiers : 4 × 250 = 1 000 FCFA.']),
 ('Entraînement',['1. Calcule 4 806 + 2 395 ; 9 000 − 3 472 ; 137 × 6 ; 864 ÷ 8.','2. Range 3 052, 3 205, 3 025 et 3 520 dans l’ordre croissant.','3. Écris 3/8 : combien de parts sont coloriées si la figure contient 8 parts égales ?','4. Convertis 3 m 25 cm en centimètres ; 2 kg 500 g en grammes.','5. Une classe achète 12 cahiers à 300 FCFA et 5 stylos à 150 FCFA. Quel est le coût total ? Avec 5 000 FCFA, quelle monnaie reçoit-elle ?'])
 ],[
 ('Corrigé commenté',['1. 7 201 ; 5 528 ; 822 ; 108. Vérifie la division par multiplication : 108 × 8 = 864.','2. 3 025 < 3 052 < 3 205 < 3 520. Compare d’abord les milliers puis les centaines, dizaines et unités.','3. Trois parts sur huit. Le dénominateur 8 indique le nombre total de parts égales.','4. 325 cm ; 2 500 g.','5. Cahiers : 12 × 300 = 3 600 FCFA. Stylos : 5 × 150 = 750 FCFA. Total : 4 350 FCFA. Monnaie : 650 FCFA.']),
 ('Défi',['Un rectangle mesure 8 m de long et 5 m de large. Périmètre : 2 × (8 + 5) = 26 m. Aire : 8 × 5 = 40 m². Explique pourquoi les unités sont différentes.']),
 ('Je vérifie',['Je relis la question ; j’écris mon opération ; je calcule ; j’écris la réponse avec son unité.'])
 ]),
('fiches-francais-cm2','CM2 • Français','Fiches de français','Lecture, grammaire, orthographe et expression écrite.',[
 ('Lecture',['Le samedi matin, Awa observe un jeune plant de tomate dans le jardin. Les feuilles sont un peu penchées. Elle arrose la terre avec une petite quantité d’eau et déplace un objet qui cachait la lumière. Le lendemain, les feuilles semblent plus droites. Awa note ses observations dans un cahier.']),
 ('À retenir',['Le sujet indique qui accomplit l’action. Le verbe exprime l’action ou l’état. L’adjectif s’accorde en genre et en nombre avec le nom.']),
 ('Entraînement',['1. Où se passe l’histoire ? Que note Awa dans son cahier ?','2. Dans « Les feuilles semblent plus droites », relève le sujet, le verbe et l’adjectif.','3. Mets au pluriel : « Le jeune plant pousse. »','4. Complète avec a ou à : Awa __ un cahier. Elle va __ la maison.','5. Écris quatre phrases pour expliquer comment prendre soin d’une plante. Utilise d’abord, ensuite et enfin.'])
 ],[
 ('Corrigé commenté',['1. Dans le jardin. Elle note ses observations sur le plant.','2. Sujet : les feuilles ; verbe : semblent ; adjectif : droites (accord avec feuilles).','3. Les jeunes plants poussent.','4. Awa a un cahier. Elle va à la maison. Astuce : si tu peux remplacer a par avait, écris a sans accent.','5. Exemple : D’abord, j’observe la terre. Ensuite, j’arrose si elle est sèche. Je place la plante à la lumière adaptée. Enfin, je note les changements.']),
 ('Relecture de ma production',['Ai-je respecté la consigne ? Mes phrases commencent-elles par une majuscule et finissent-elles par un point ? Mes sujets et verbes sont-ils bien accordés ?']),
 ('Pour aller plus loin',['Choisis trois noms de ton texte, trouve un adjectif pour chacun et transforme-les au pluriel.'])
 ]),
('mathematiques-exercices-6e','6e • Mathématiques','Mathématiques : exercices de 6e','Calcul, fractions, proportionnalité et géométrie.',[
 ('Méthodes',['Dans un calcul avec plusieurs opérations, commence par les parenthèses, puis les multiplications et divisions. Pour additionner deux fractions de même dénominateur, additionne les numérateurs et conserve le dénominateur.']),
 ('Exemple guidé',['5 × (12 − 4) + 3 = 5 × 8 + 3 = 43.']),
 ('Exercices',['1. Calcule 45 + 7 × 6 ; 120 ÷ (8 + 4) ; 7,5 + 3,08 ; 14,2 − 6,75.','2. Calcule 2/9 + 4/9 et 7/10 − 3/10 ; simplifie si possible.','3. Pour 4 mangues on paie 600 FCFA. Si le prix par mangue est constant, combien coûtent 10 mangues ?','4. Un rectangle mesure 12 cm sur 7 cm. Calcule son périmètre et son aire.','5. Trace un segment AB de 6 cm. Place son milieu M. Quelle est la longueur AM ? Donne une justification.'])
 ],[
 ('Corrigé commenté',['1. 87 ; 10 ; 10,58 ; 7,45. Aligne les virgules pour les nombres décimaux.','2. 6/9 = 2/3 ; 4/10 = 2/5.','3. Prix unitaire : 600 ÷ 4 = 150 FCFA ; 10 × 150 = 1 500 FCFA.','4. P = 2 × (12 + 7) = 38 cm. A = 12 × 7 = 84 cm².','5. AM = MB = 3 cm, car un milieu partage un segment en deux segments de même longueur.']),
 ('Défi',['Un réservoir contient 24 litres. On utilise 1/4 du contenu. Quantité utilisée : 24 ÷ 4 = 6 L. Il reste 18 L. Écris maintenant un problème du même type et échange-le avec un camarade.']),
 ('Conseil',['Justifie tes calculs avec une phrase et indique les unités.'])
 ]),
('francais-comprehension-6e','6e • Français','Compréhension de texte','Un récit original, des indices et des réponses justifiées.',[
 ('Le carnet du marché',['Un matin, Koffi accompagne sa tante au marché. Elle lui confie un petit carnet dans lequel elle a noté les achats à faire. Au premier étal, Koffi remarque qu’il ne retrouve plus le carnet. Il retourne calmement vers le vendeur de fruits, où il avait posé son sac. Le vendeur lui tend le carnet, qu’il avait mis de côté. Koffi remercie le vendeur et décide de ranger désormais ses affaires dans la poche intérieure de son sac. Sa tante lui demande de raconter ce qui s’est passé. Il explique les étapes dans l’ordre, sans cacher son oubli.']),
 ('Méthode',['Relis la question. Repère les indices. Réponds par une phrase complète ; cite quelques mots du texte lorsque la réponse doit être justifiée.']),
 ('Questions',['1. Qui sont les personnages principaux ? Où se passe l’action ?','2. Quel problème rencontre Koffi ?','3. Pourquoi revient-il vers le vendeur de fruits ?','4. Quelle nouvelle habitude décide-t-il d’adopter ?','5. Que révèle sa façon de raconter l’événement ? Justifie avec le texte.'])
 ],[
 ('Corrigé indicatif',['1. Koffi, sa tante et le vendeur de fruits. L’action se déroule au marché.','2. Il ne retrouve plus le carnet des achats.','3. Il revient car il y avait posé son sac ; il pense avoir oublié le carnet près de cet étal.','4. Il décide de ranger ses affaires dans la poche intérieure de son sac.','5. Il est honnête et ordonne son récit : il « explique les étapes dans l’ordre, sans cacher son oubli ». D’autres formulations justifiées sont possibles.']),
 ('Activité d’écriture',['Rédige un court récit de cinq à sept phrases : un objet perdu puis retrouvé. Présente la situation, le problème, les actions et la fin. Utilise au moins deux connecteurs temporels.']),
 ('Grille de relecture',['Situation compréhensible ; événements dans l’ordre ; verbes cohérents ; phrases terminées ; réponse relue.'])
 ]),
('sciences-decouverte-vivant-5e','5e • Sciences','Découverte du vivant','Observer, comparer et expliquer les besoins du vivant.',[
 ('Notions essentielles',['Les êtres vivants se développent et échangent avec leur milieu. Les plantes vertes utilisent notamment lumière, eau et dioxyde de carbone pour produire de la matière organique. Les animaux prélèvent de la nourriture dans leur environnement.']),
 ('Observation guidée',['Deux plants de haricot comparables sont placés dans les mêmes conditions d’eau et de température. L’un reçoit de la lumière, l’autre est placé à l’ombre profonde. On observe chaque jour leur aspect durant une courte période. Un seul facteur doit varier pour étudier raisonnablement son effet.']),
 ('Questions',['1. Quel facteur est changé dans cette expérience ? Quels facteurs restent comparables ?','2. Que peut-on mesurer ou observer chaque jour ?','3. Construis une chaîne alimentaire simple avec herbe, sauterelle et oiseau.','4. Pourquoi faut-il répéter une expérience avant de conclure ?','5. Propose une action pour préserver les êtres vivants dans la cour de ton établissement.'])
 ],[
 ('Corrigé commenté',['1. La lumière. L’eau, la température, l’espèce et la taille initiale sont comparables.','2. Hauteur, nombre de feuilles, couleur et aspect ; noter sans arracher les plants.','3. Herbe → sauterelle → oiseau. Les flèches indiquent le transfert de matière et d’énergie de l’aliment vers celui qui le consomme.','4. La répétition permet de vérifier que les résultats ne sont pas dus au hasard ou à un plant particulier.','5. Exemple : préserver une zone végétalisée, éviter les déchets, observer les animaux sans les déranger.']),
 ('Carnet d’observation',['Date | Plant A (lumière) | Plant B (ombre) | Observation commune. Reproduis ce tableau dans ton cahier. Indique la mesure et son unité chaque jour.']),
 ('Attention',['Les résultats proposés sont des hypothèses : ne remplace pas tes observations réelles par des résultats inventés.'])
 ]),
('methode-travail-scolaire','Tous niveaux • Méthodologie','Méthode de travail scolaire','S’organiser, comprendre, mémoriser et progresser.',[
 ('1. Prépare ton travail',['Recopie les tâches, les échéances et le matériel nécessaire. Classe les tâches selon leur priorité et leur durée. Prévois un moment calme et une pause adaptée.']),
 ('2. Apprends activement',['Lis une partie du cours, ferme ton cahier puis reformule l’idée avec tes mots. Vérifie ensuite. Pour une leçon, fais une petite fiche avec les notions essentielles et un exemple.']),
 ('3. Exerce-toi',['Commence par un exercice accessible. Corrige-le et note l’erreur à comprendre. Reviens sur les difficultés les jours suivants, plutôt que de tout revoir à la veille d’une évaluation.']),
 ('4. Utilise SCHOOLNET',['Consulte les cours et l’emploi du temps. Vérifie les consignes et dates de remise des activités ; lis les corrections. Si une information n’est pas comprise, contacte l’enseignant par le canal prévu. Garde tes identifiants personnels.'])
 ],[
 ('Mon planning de la semaine',['Lundi : tâche prioritaire __________ ; durée prévue ______ ; fait □','Mardi : tâche prioritaire __________ ; durée prévue ______ ; fait □','Mercredi : tâche prioritaire ________ ; durée prévue ______ ; fait □','Jeudi : tâche prioritaire ___________ ; durée prévue ______ ; fait □','Vendredi : tâche prioritaire ________ ; durée prévue ______ ; fait □','Week-end : revoir une difficulté ou préparer les prochaines tâches.']),
 ('Mon bilan',['Qu’ai-je compris cette semaine ? __________________________','Quelle difficulté dois-je revoir ? _________________________','Qui peut m’aider ? _______________________________________','Quel petit objectif vais-je fixer pour la semaine prochaine ?']),
 ('Conseil au parent',['Encourage l’effort, vérifie le planning avec l’apprenant et invite-le à expliquer ce qu’il a compris, plutôt que de répondre à sa place.'])
 ])
]

def p(c,t,style,x,y,w):
    # Paragraph escape preserves operators and markup as literal educational text.
    q=Paragraph(escape(t),styles[style]); _,h=q.wrap(w,1000)
    if y-h<46: raise RuntimeError(f'Page overflow: {t[:50]}')
    q.drawOn(c,x,y-h); return y-h

def page(c,subject,title,lead,sections,n):
    c.setFillColor(navy); c.rect(0,H-166,W,166,fill=1,stroke=0)
    c.setFillColor(teal); c.rect(0,H-166,9,166,fill=1,stroke=0)
    c.setFont('Bold',10); c.setFillColor(white); c.drawString(40,H-32,'SCHOOLNET   /   BIBLIOTHÈQUE')
    c.setFont('Body',10); c.drawString(40,H-52,subject)
    y=p(c,title,'title',40,H-66,W-80)
    p(c,lead,'lead',40,y-8,W-80)
    y=H-188
    for heading,lines in sections:
        y=p(c,heading,'heading',40,y,W-80)-6
        for line in lines:
            y=p(c,line,'body',40,y,W-80)-7
        y-=10
    if y>145:
        y=p(c,'Mes réponses / mes notes' if n==1 else 'Mes notes de révision','heading',40,y-10,W-80)-12
        c.setStrokeColor(HexColor('#C8DAD8')); c.setLineWidth(.5)
        while y>65:
            c.line(40,y,W-40,y); y-=23
    c.setStrokeColor(HexColor('#B9D4D0')); c.line(40,38,W-40,38)
    c.setFont('Body',8); c.setFillColor(navy); c.drawString(40,22,'Support original SCHOOLNET • Entraînement complémentaire • Janvier 2027')
    c.drawRightString(W-40,22,f'{n} / 2')
    c.showPage()

for slug,subject,title,lead,p1,p2 in DATA:
    path=OUT/(slug+'.pdf')
    c=canvas.Canvas(str(path),pagesize=A4,pageCompression=1,invariant=1)
    c.setTitle(title); c.setAuthor('SCHOOLNET')
    page(c,subject,title,lead,p1,1)
    page(c,subject,'Correction et révision' if slug!='methode-travail-scolaire' else 'Mon plan de travail','Vérifie tes réponses et poursuis tes apprentissages.',p2,2)
    c.save()
    print(path.name,path.stat().st_size)
