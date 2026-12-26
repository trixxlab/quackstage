# Le Labo

Le Labo joue à ton jeu sans l'afficher, plusieurs parties à la fois et bien plus vite qu'en vrai. Il répond à cinq
questions :

| Bouton | Outil | Question |
| --- | --- | --- |
| **Chercher les plantages** | `lab_play` | Le jeu tient-il ? |
| **Qui a cassé ?** | `lab_find_cause` | Quel changement l'a cassé, à la ligne près ? |
| **Effet domino** | `lab_compare` | Que change vraiment une modification, et dans quel ordre ? |
| | `lab_try_variants` | Lequel de ces réglages ou de ces bouts de code marche le mieux ? |
| | `lab_tune` | Quelles valeurs amènent le jeu à mon but ? |

Il lance aussi les [contrôles](checkup.md) du code, des modèles, des niveaux, des menus et de la publication.

Il n'écrit jamais dans le projet, et chaque partie cachée reçoit un dossier `user://` vide : tes sauvegardes ne sont ni
lues ni touchées. Il lui faut Windows ou Linux.

Ouvre-le avec **Quackstage → Ouvrir Director Studio**, onglet **Labo**. Les boutons jouent la scène principale avec un
robot. L'IA peut en faire plus : ses outils sont dans le groupe `godot-lab`.

## Un scénario

| Argument | Ce qu'il veut dire |
| --- | --- |
| `scene`, `seconds` | quoi jouer et combien de temps, en temps du jeu (20 s, ou 10 s pour une comparaison) |
| `games` ou `seeds` | combien de parties, ou quelles graines. La même graine donne la même partie |
| `events` | des touches à un `time` ou une `frame`. Sans elles, un robot utilise les actions du projet |
| `set` | des valeurs de nœuds changées au départ de la scène |
| `expect` | des règles : `{"node": "Player", "property": "health", "op": ">=", "value": 0}` |
| `measure` | des valeurs à relever : `{"score": {"node": "Hud", "property": "score", "how": "max"}}` |

Une partie échoue quand un script fait une erreur, quand le jeu plante, se fige ou se ferme, ou quand une règle est
brisée. Une règle vaut `always` (toujours, à partir de `after` secondes), `once` (au moins une fois) ou `end` (à la
fin). Elle peut aussi compter les nœuds d'un `group`. `"."` est la racine de la scène et `/root/Nom` un autoload. Une
`property` peut aller plus loin, à travers les objets, les dictionnaires et les listes : `position:x`,
`state:rides:0:price`. Quand `set` nomme un endroit que le jeu n'a pas encore construit, il est changé dès qu'il
existe, dans les 3 premières secondes de jeu.

Un échec vient avec son message, son fichier, sa ligne, la pile d'appels, et le moins de touches possible pour le
reproduire.

## Qui a cassé ?

1. Le jeu est joué jusqu'à ce qu'il échoue, puis deux fois de plus pour vérifier que l'échec est stable.
2. Les touches inutiles sont retirées.
3. Les points de retour sont joués, plusieurs à la fois, pour trouver le dernier qui tient et le premier qui échoue.
4. Les changements entre les deux sont séparés en fichiers, puis en groupes de lignes, et retirés tant que le jeu
   échoue de la même façon.
5. Les lignes fautives seules sont enlevées du projet d'aujourd'hui. S'il tient alors, la réponse est `confirmed`.

| Verdict | Ce qu'il veut dire |
| --- | --- |
| `found` | `broken_by` donne les lignes fautives, `last_good` et `first_bad` les points de retour qui les entourent |
| `not_failing` | ce scénario ne montre pas le bug : ajoute une règle, des touches ou des graines |
| `always_failing` | le plus ancien point de retour échouait déjà |
| `unknown_origin` | aucun ancien point de retour n'a pu être joué sans l'échec |
| `unstable` | les mêmes touches n'échouent pas toujours |

## Effet domino

L'ancienne version est jouée une fois, et chaque valeur de chaque nœud est notée, image par image. Puis elle est
rejouée à côté de la version actuelle. Une valeur qui diffère déjà entre deux parties de la même version est écartée. Il
reste le changement lui-même (première image), puis ce qui en découle, dans l'ordre. Les objets et les dictionnaires
que portent les nœuds sont suivis aussi, jusqu'à quatre niveaux de profondeur.

## Trouver les bons réglages

`lab_tune` prend un à quatre nombres avec leurs limites, et un but :

```json
{
  "scene": "res://duel.tscn", "seconds": 30, "games": 10,
  "tune": [{"node": "Boss", "property": "health", "min": 50, "max": 500}],
  "expect": [{"node": "Hero", "property": "won", "value": true, "when": "end"}],
  "goal": {"pass_rate": 0.6}
}
```

Le but est une part de parties qui respectent les règles (`pass_rate`), une valeur pour une mesure
(`{"measure": "length", "value": 90}`), ou le meilleur d'une mesure (`{"measure": "gold", "best": "max"}`).

Chaque essai joue les mêmes graines : deux essais ne diffèrent que par leurs réglages. La recherche se répand sur toute
la plage, puis se resserre autour du meilleur essai. À la fin, chaque réglage est déplacé seul d'un bout à l'autre, et
les meilleures valeurs sont rejouées sur d'autres graines.

| Réponse | Ce qu'elle veut dire |
| --- | --- |
| `reached` | le but est atteint, à `within` près |
| `closest` | il ne l'est pas, après ce nombre d'essais |
| `no_effect` | aucun de ces réglages ne change le résultat |
| `idle_settings` | les réglages qui ne changent rien ici |
| `on_other_games`, `unsure` | ce que les mêmes valeurs donnent sur d'autres graines, et si elles se contredisent |

Rien n'est écrit dans le projet. Une part de parties demande beaucoup de parties : avec 10, une seule pèse déjà 10 %. Un
robot, ou des touches fixes, n'est pas un joueur : ces chiffres sont un point de départ.

## Le gardien

Quand il est activé, le gardien joue quelques secondes après chaque série de changements de l'IA. Si le jeu casse, il
cherche la cause et ouvre le panneau. S'il tient, il cherche dans le code les nouvelles erreurs qui le casseraient plus
tard (voir [Les contrôles](checkup.md)). L'IA lit le même verdict avec `lab_result`. Il est désactivé au départ, et cède la
place à toute autre expérience.

## Le reçu

Avant de dire que son travail est fini, l'IA a pour consigne de demander `work_receipt`. La réponse tient en deux lignes
(en anglais) : ce qui a été joué sans l'afficher, et ce qui a été regardé dans le jeu lancé.

> Played out of sight: 4 games of res://main.tscn, 20 s of play in all. Nothing broke.
> 2 pictures of the running game, the last one at 18:48:05 in res://.dcc-mcp/game.png. The game ran for 2.7 s and
> logged no error.

Une partie ou une image ne compte que pour les fichiers avec lesquels elle a été faite. Si l'un d'eux a changé depuis,
par qui que ce soit, la ligne dit « Not played » (pas joué) ou « Not looked at » (pas regardé) et nomme les fichiers. Une
image compte à partir du lancement du jeu : un jeu déjà lancé ne montre pas un changement fait ensuite. Les notes (`.md`)
ne comptent pas comme un changement.

| Champ | Sens |
| --- | --- |
| `proof` | `played_and_pictured` (joué et photographié), `played`, `pictured` ou `none` (rien) |
| `played` | les parties de `lab_play` et du gardien : nombre, échecs, secondes, scènes, et ce qu'elles ont attrapé |
| `pictures` | le nombre d'images, la dernière, la durée du jeu lancé et ses erreurs |
| `one_color` | la dernière image n'a qu'une seule couleur : il n'y a rien à y voir |
| `changed_since` | les fichiers changés depuis la dernière partie ou la dernière image |
| `checks` | les [contrôles](checkup.md) faits sur cette version |

Une bonne partie n'en cache pas une mauvaise : les deux restent sur le reçu jusqu'au prochain changement du projet. Tu le
vois aussi, dans l'activité de [Director Studio](director-studio.md).

Mesuré sur un projet de 5 000 fichiers avec un i5-12400F : environ 1 s, sans ralentir l'éditeur. La première fois, des
fichiers jamais ouverts peuvent demander plus de temps.

## Comment ça marche

Chaque partie est un Godot à part, lancé avec `--headless --fixed-fps 60 --script`. La graine est fixée, et l'autre
version du projet est posée par-dessus les fichiers, comme un paquet de ressources, avant le chargement des autoloads.
Seuls les fichiers qui diffèrent sont copiés.

Mesuré sous Windows avec Godot 4.8 et un i5-12400F : quatre parties de 30 s en 0,6 s sur un petit jeu d'essai. Sur un
vrai jeu de 765 Mo, quatre parties de 20 s en 10 s, et la ligne fautive parmi trois changements séparés en 40 s environ
et 13 parties.

## Limites

- Rien n'est dessiné : les images, les shaders et la fluidité ne sont pas contrôlés. Un résultat vert veut dire que le
  jeu a tourné, pas qu'il est beau à voir. L'IA a pour consigne d'ouvrir une image du jeu lancé avant de dire qu'un
  changement visible marche. C'est une consigne, pas une garantie : demande-lui l'image, ou le reçu.
- Le reçu sait qu'une image a été prise, pas que l'IA l'a ouverte. Il ne peut pas non plus empêcher l'IA de dire « c'est
  fini ». Seuls les 20 derniers résumés survivent à la fermeture de l’éditeur.
- `randomize()`, la vraie horloge, les fils d'exécution et le réseau rendent une partie différente d'une fois à l'autre.
- Les parties cachées lancent le code du projet. Ce que le jeu fait hors de `user://` (un serveur, un fichier au chemin
  complet), il le fait vraiment.
- Voir les erreurs de script demande Godot 4.5 ou plus récent. Avant, seuls les plantages et les règles sont vus.
- Une ancienne version utilise les images, les sons et les modèles d'aujourd'hui. Elle ne peut pas être jouée si son
  code C# diffère, s'il lui faut un `class_name` disparu, ou si un fichier modifié était trop gros pour un point de
  retour.
- La cause est cherchée dans les points de retour de ce dossier (les 40 derniers), pas dans Git.
- Une expérience à la fois, 160 parties au plus, ou 400 pour `lab_tune`.

## Preuves visuelles

Pour un changement visible, appelle `work_receipt` avec `{"require_visual":true}`. L’adaptateur
renvoie `visual_gate_blocked` si les parties courantes manquent ou échouent, si des erreurs
ont été relevées, ou si la dernière capture admissible est uniforme, absente ou différente
des pixels du jeu. Limites de 16 mégapixels et 64 Mio par PNG. Les motifs figurent dans
`visual_gate`. Ouvre toujours l’image pour juger le résultat artistique. Ce contrôle ne prouve
ni la consultation de l’image ni la réussite de contrôles jamais lancés.

Director Studio → Reçus affiche les 20 derniers résumés enregistrés dans
`.godot/dcc_mcp_godot/receipts.json`. Vérifie `history_saved` en cas de problème.
`previous_receipt` est historique. Après redémarrage, il faut rejouer et refaire la capture.

## Retrouver une régression dans Git

Dans un dépôt de confiance contenant project.godot à la racine, lance
`dcc-mcp-godot regression --project . --good HEAD~10 --bad HEAD --probe check.gd --workers 2`.
Le script de test reste identique pour chaque version. Il doit étendre SceneTree, afficher une
seule ligne QS_PASS ou QS_FAIL puis appeler quit(0). Par exemple :

```gdscript
extends SceneTree
func _init() -> void:
    var scene = load("res://main.tscn").instantiate()
    print("QS_PASS" if scene.has_node("Player") else "QS_FAIL")
    scene.free()
    quit(0)
```

La commande vérifie les bornes, cherche par dichotomie et rejoue les deux versions voisines.
Elle suppose une seule transition sur la lignée du premier parent, limitée à 4 096 commits.
Une erreur d’import, un résultat instable ou un délai dépassé rend le verdict incertain.
Code 0 si une frontière est trouvée. Prévois une copie temporaire du dépôt ou deux avec
les bornes en parallèle. Seuls les fichiers commités sont repris, sans initialiser les
sous-modules. Les anciennes versions et la sonde s’exécutent avec tes permissions.
