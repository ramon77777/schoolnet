# SCHOOLNET Général — SG-8 : préparation de l’ouverture

## Périmètre livré

Trois pages réutilisent public_pages et son éditeur existant : `/aide-inscription`, `/confidentialite` et `/conditions-utilisation`. Le corps est du texte simple ; les lignes commençant par `## ` deviennent des titres de section. React échappe le texte, sans interprétation HTML. La visibilité reste administrable. Les liens sont accessibles dans le pied de page existant et avant le consentement du formulaire public, dans un nouvel onglet pour conserver la saisie.

Le courriel `assistance@schoolnet.example` et le téléphone `+225 00 00 00 00 00` sont des exemples demandés par le propriétaire. La page Contact les identifie explicitement et ne crée aucun lien d’appel ou d’envoi, même si une URL manuelle est renseignée sur l’exemple. Le Super Administrateur les remplace dans **Site public → Contact** ; les véritables coordonnées rétablissent les liens habituels. Aucune boîte e-mail, ligne téléphonique ni configuration d’envoi n’est créée.

Le nouvel onglet **Site public → Préparer l’ouverture** lit les pages, coordonnées et offres. Il conserve une distinction entre contenu publié et validation d’exploitation. Une erreur de lecture ne confirme aucun état. Les validations manuelles ne sont jamais cochées automatiquement.

## Données et publication

`supabase/seeds/sg8_public_opening.sql` contient uniquement des écritures ciblées sur les trois tables publiques du CMS. Il ne crée aucun objet SQL et ne change aucun droit. Il conserve les pages existantes, remplace uniquement les coordonnées encore vides ou « À renseigner », n’ajoute pas de lien de pied de page en double et n’écrase aucune modification administrative lors d’une réexécution. Le schéma et les politiques existants suffisent.

Les inscriptions, événements d’inscription, affectations de classe, demandes publiques, comptes, abonnements, tarifs et périmètres R2.5 ne sont pas modifiés par ce lot. Aucune invitation ni notification n’est envoyée. L’envoi et le consentement du formulaire gardent leur fonctionnement actuel ; aucun consentement contractuel supplémentaire n’est enregistré.

La version applicative est publiée avant le contenu pour que les routes et les gardes des exemples soient disponibles. Le contenu est ensuite installé dans une transaction atomique. En cas de retrait souhaité, conserver les textes et utiliser leur visibilité dans le CMS ; ne pas rejouer une ancienne version sur des coordonnées modifiées par l’administrateur.

## Vérifications

| Contrôle | Résultat |
| --- | --- |
| Contacts d’exemple, remplacement par coordonnées réelles et texte des pages | 6 tests Node réussis |
| Non-régression offres et catalogue famille | 9 tests Node réussis |
| Installation CMS, réexécution et conservation des modifications administrateur | 13 contrôles SQL réussis dans une transaction annulée |
| Compilation TypeScript et Vite | Réussie |
| Lint | 0 erreur ; 12 avertissements préexistants |

La fixture de recette ne sert qu’au projet schoolnet-auth-sandbox. Elle crée les trois tables CMS absentes de ce bac à sable dans une transaction terminée par ROLLBACK. Elle ne remplace aucune table existante. Le script de production contient uniquement le seed, jamais la fixture.

Commandes :

```sh
node --experimental-strip-types --test tests/sg8/public-information.test.mjs tests/sg6/offers.test.mjs tests/sg7/course-memberships.test.mjs
node tests/sg8/compose-sandbox.mjs > /tmp/schoolnet-sg8-cms-sandbox.sql
npm run lint
npm run build
```

Les contrôles de publication et les empreintes des dossiers sont regroupés dans `supabase/verification/sg8_opening_readonly.sql`. Référence avant SG-8 : inscriptions 3, empreinte `2dfbaba043417c502df58ac232eabb37` ; événements 5, empreinte `17f7d92ec04d23c0b5f2a01ca035b44a` ; affectations `e5cb66c87f33ac6a871746fe2bb2cd1a`.

## Décisions avant lancement

Les textes de confidentialité et d’utilisation sont explicitement des versions de préparation, éditables. Ils n’inventent ni identité juridique, ni adresse, ni durée de conservation, ni remboursement, ni formalité administrative accomplie. Leur publication ne clôt pas la préparation de conformité. Les points à compléter sont détaillés dans `docs/operations/schoolnet-general-opening.md`.

Références consultées le 1er janvier 2027 : [ARTCI — information et droits des personnes](https://artci.ci/faq/), [IANA — domaine .example](https://www.iana.org/domains/root/db/example.html), [Supabase — sauvegardes](https://supabase.com/docs/guides/platform/backups). L’ARTCI fournit les rubriques d’information à compléter ; cela ne constitue pas une validation juridique de SCHOOLNET. Le domaine d’exemple est réservé à la documentation. Une sauvegarde de la base ne contient pas les octets des objets Storage.
