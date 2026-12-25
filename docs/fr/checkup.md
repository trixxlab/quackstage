# Les contrôles

Les contrôles cherchent ce qu'une IA rate sans afficher d'erreur : un fichier qui n'existe pas, un modèle troué, un
endroit où le joueur reste coincé, un bouton que personne ne peut cliquer. Ils tournent dans des copies cachées de
Godot, à côté de ton travail.

Ouvre-les avec **Quackstage → Ouvrir Director Studio**, onglet **Contrôles**. L'IA a les mêmes outils dans le groupe
`godot-checkup`.

| Bouton | Outil | Question |
| --- | --- | --- |
| **Code et fichiers** | `check_project`, `areas: ["code"]` | Tout ce que le code nomme existe-t-il ? |
| **Modèles 3D et animations** | `check_project`, `areas: ["models", "animations"]` | Ces modèles peuvent-ils aller dans un jeu ? |
| **Explorer le niveau** | `check_world` | Le joueur peut-il tomber dehors, se coincer ou rater quelque chose ? |
| **Menus sur tous les écrans** | `check_interface` | Tout le monde peut-il lire et utiliser les menus ? |
| **Prêt à publier ?** | `check_project`, `areas: ["release"]` | On y va, ou pas ? |
| **Réparer un modèle…** | `repair_model` | Un Blender caché peut-il le réparer ? |

`lab_tune`, qui cherche les réglages pour atteindre un but, est dans [Le Labo](labo.md#trouver-les-bons-réglages).

Chaque problème vient avec son fichier, sa ligne ou son nœud, et quoi faire. Clique dessus pour y aller. Les erreurs
cassent le jeu, les avertissements méritent un coup d'œil, les remarques ne sont que des remarques.

**Nouveau ou ancien ?** Le code, les niveaux et les menus sont aussi contrôlés tels qu'ils étaient avant le premier
changement de l'IA dans cette session. Ce qu'elle vient de casser passe en premier, avec `new: true`. `since` choisit
un autre point de retour, et `"none"` saute la comparaison. Un modèle est nouveau quand son fichier a changé.

Le gardien du Labo s'en sert aussi : quand le jeu marche encore après un changement, il cherche les nouvelles erreurs
dans le code, comme un mauvais chemin dans une fonction que personne n'a encore appelée.

## Code et fichiers

- Des fichiers, des scènes et des ressources qui n'existent pas, ou dont les majuscules diffèrent. Windows pardonne, un
  jeu exporté non.
- Des signaux reliés à une méthode disparue, des nœuds absents de la scène, des scripts qui ne compilent pas.
- Des actions, des groupes et des animations qui n'existent pas, avec le nom probable.
- La même fonction copiée dans deux scripts, en remarque.
- Des fichiers écrits dans `res://`, ce qu'un jeu exporté ne peut pas faire.

## Modèles et animations

| Contrôle | Précisions |
| --- | --- |
| Triangles, textures, surfaces | le budget suit le moteur de rendu du projet ; `budget` le change |
| Trous, miettes, parties à l'envers | un trou est une petite ouverture dans une pièce ; un dessous ouvert n'en est pas un |
| Pivot, taille, échelle inégale | un pivot loin du modèle, une chaise de 40 m de haut |
| Coordonnées de texture, normales, fausse transparence | |
| L'intrus | bien plus ou bien moins détaillé que les autres modèles du projet |
| Pistes cassées, animations vides | une animation qui bouge un os ou un nœud inexistant |
| Boucles | un cycle qui ne boucle pas, ou qui saute quand il recommence |
| Pieds qui glissent | mesuré sur le pied le plus bas d'un personnage debout |

`walk_speeds` donne la vitesse à laquelle les pieds de chaque marche ne glissent pas.

### Réparer

Un Blender caché travaille sur une copie. Le fichier d'origine ne change jamais, et rien n'est ajouté au projet tant que
tu ne cliques pas sur **Garder le modèle réparé** (`save_as`), qui écrit un nouveau fichier.

Il recolle les points séparés, enlève les miettes, bouche les trous, tourne les faces vers l'extérieur, ajoute les
normales manquantes et ramène le pivot sous le modèle. S'il y a trop de triangles, il fait une forme plus légère, puis
repeint dessus la couleur, la rugosité, le métal et le relief. Il s'arrête avant que la forme bouge de plus de 1,5 % de
sa taille : `budget_too_low` le signale. `height` fixe la taille en mètres et `collision: "convex"` ajoute une forme de
collision simple. Regarde les images avant et après : ce sont elles qui jugent.

Blender est trouvé grâce au réglage de l'éditeur **FileSystem › Import › Blender**, ou dans son dossier habituel.

Mesuré sur trois modèles faits par une IA, avec Blender 5.3 et un i5-12400F :

| Triangles avant | Après | Plus grand écart de forme |
| ---: | ---: | ---: |
| 284 816 | 19 838 | 0,59 % |
| 280 038 | 7 957 | 1,27 % |
| 19 112 | 8 000 | 0,36 % |

Chacun a pris de 6 à 38 secondes, selon ce que faisait le PC à côté. Alléger une forme peut la déchirer : la réparation
referme ce qu'elle déchire et compte ce qui reste, soit 30 trous minuscules dans le premier modèle et aucun dans les
autres.

## Niveaux

L'explorateur utilise la forme de collision du joueur, pas à pas, dans tout le niveau : il marche, tombe et saute, en 3D
et en 2D. La vitesse et le saut sont lus dans le script du joueur.

| Trouvaille | Ce qu'elle veut dire |
| --- | --- |
| `fall_out`, `jump_out` | le joueur peut quitter le niveau et tomber sans fin |
| `trap` | un endroit où le joueur entre et d'où il ne sort plus |
| `unreachable` | une zone que le joueur ne peut jamais toucher |
| `walk_through` | un grand objet sans collision |
| `floating`, `buried` | un objet en l'air ou dans le sol, contrairement aux autres de son genre |
| `off_navmesh`, `no_navmesh` | un personnage qui cherche son chemin hors de la zone de navigation, ou sans elle |
| `bad_start` | le joueur ne peut pas quitter son point de départ |

La carte montre le départ en jaune, ce qui est atteint en vert, ce qui ne l'est pas en rouge, les chutes en orange.

Un niveau généré est exploré dans 8 mondes, ou jusqu'à 100 avec `worlds`. Un problème dit alors dans combien d'entre eux
il apparaît : `worlds: "3/6"`. Si le niveau lit sa graine dans une propriété, donne `seed_into`.

L'explorateur n'ouvre pas les portes, ne grimpe pas aux échelles, ne prend pas les ascenseurs et ne se bat pas. Nomme les
endroits qui se trouvent derrière dans `starts`, ou dans `ignore`. S'il dit qu'une valeur a été devinée, donne `speed` ou
`jump_height`.

## Menus

La scène principale et chaque interface plein écran sont affichées en quatre tailles, plus un téléphone et une tablette
quand le projet est prévu pour eux, dans chaque langue du projet, et une fois avec des textes plus longs.

Il trouve les boutons hors de l'écran, cachés par autre chose ou trop petits pour un doigt, les textes coupés, qui se
chevauchent, trop petits ou peu contrastés, les lettres manquantes, les textes oubliés dans la traduction, et les menus
inutilisables à la manette. Le croquis montre le pire écran, avec les problèmes en rouge.

Certains jeux ne construisent aucun menu quand ils tournent sans écran. Le contrôle propose alors de réessayer avec une
vraie fenêtre (`window: true`). Elle s'ouvre hors de la vue, mais prend le clavier quelques secondes. Une taille plus
grande que ton écran peut être refusée : `skipped` en donne la liste.

## Prêt à publier ?

Tous les contrôles du projet, deux parties de 10 s, puis : les clés et mots de passe laissés dans le code, les adresses de
ton propre ordinateur, les réglages d'export, les modèles d'export absents, les fichiers que le jeu lit mais que l'export
oublie, l'icône et la version, les permissions sensibles, les sons et polices sans licence, les fichiers de travail. Une
clé n'est jamais écrite dans le rapport.

| Verdict | Ce qu'il veut dire |
| --- | --- |
| `no_go` | au moins une erreur |
| `go_with_reserves` | aucune erreur, mais des avertissements à lire |
| `go` | ces contrôles n'ont rien trouvé |

`go` n'est pas une promesse : il faut encore que quelqu'un joue au jeu.

## Limites

- Windows et Linux seulement, comme le Labo. Les réparations demandent Blender.
- Rien n'est dessiné : les couleurs de la scène 3D, les shaders, les lumières et la fluidité ne sont pas contrôlés. Le
  contraste d'un texte est calculé d'après ses couleurs, pas d'après une image. Pour le reste, l'IA a pour consigne de
  [regarder le jeu lancé](labo.md#limites).
- Les modèles sont lus tels que Godot les a importés. Un nouveau fichier doit d'abord être importé.
- Les chemins que le code fabrique pendant le jeu ne peuvent pas être contrôlés.
- Un très grand niveau peut ne pas être exploré en entier : `unfinished` le signale.
- Un contrôle ou une expérience à la fois.

Mesuré avec Godot 4.8 et un i5-12400F : 1 702 modèles, tout le code et les contrôles de publication d'un vrai jeu en 72 s.
