# Les briques : sensations, musique et rires, prêts à l'emploi

Une **brique** est un morceau de jeu qui marche tout de suite, en 2D et en 3D, dans n'importe quel genre de jeu. Elle est
copiée dans ton projet sous forme de scènes et de scripts ordinaires. Elle marche encore si tu retires cet addon, et il
n'y a ni licence à acheter, ni compte, ni serveur.

Ouvre **Quackstage → Ouvrir Director Studio**, onglet **Briques**, et clique sur **Ajouter**. Ou demande à l'IA : « rends
les coups plus forts », « compose une musique inquiétante pour la grotte », « rends ça drôle ».

![L'onglet des briques](../images/fr/bricks.png)

| Brique | Ce que tu obtiens | Nom dans les scripts |
| --- | --- | --- |
| [Sensations](#sensations) | Des coups, des sauts, des pièces et des boutons qu'on ressent | `Feel` |
| [Musique vivante](#musique-vivante) | Une musique en couches qui suit le danger | `Music` |
| [Personnages agréables](#personnages) | Un personnage 2D, un 3D, et une caméra | scènes |
| [Bazar](#bazar) | 22 façons de changer n'importe quel jeu pour rire, avec des votes | `Party` |
| [Clips à partager](#clips) | F8 écrit une vidéo verticale des dernières secondes | `Clips` |
| [Défi du jour](#défi-du-jour) | Le même tirage pour tout le monde, un résultat en émojis, des trophées | `Challenge` |
| [Voix rigolotes](#voix) | Des personnages qui baragouinent pendant que leur texte s'affiche | `Voices` |
| Bac à sable | Un petit lieu pour essayer tout ça | scènes |

Tout essayer en une minute : ajoute **Bac à sable**, **Sensations**, **Bazar** et **Clips à partager**, puis joue
`res://bricks/playground/playground_3d.tscn`. F9 tire une surprise, F8 garde un clip.

Les réglages d'une brique sont dans l'inspecteur de sa scène, `res://bricks/<nom>/<nom>.tscn`. **Retirer** enlève les
fichiers ajoutés, et garde ceux que tu as modifiés.

![Huit moments du bac à sable](../images/bricks/playground.jpg)

## Sensations

```gdscript
Feel.play("hit", enemy)
```

Une ligne donne un bref arrêt, une secousse, un écrasement, des étincelles, un son différent à chaque fois et la vibration
de la manette. Les boutons, les sauts et les atterrissages ne demandent aucune ligne.

- **Moments** : `hit`, `hurt`, `jump`, `land`, `dash`, `coin`, `gem`, `heal`, `power_up`, `shoot`, `slash`, `explosion`,
  `death`, `win`, `lose`, `boing`, `splat`, `fart`, `click`…
- **Styles** : `punchy`, `cartoon` (BOUM !), `soft` et `retro`, avec `Feel.look`.
- Les pièces ramassées à la suite montent la gamme.
- Les secousses et les flashs rendent certains joueurs malades. Mets `Feel.strength` (0 à 2) et `Feel.flashes` dans tes
  options.

Morceaux séparés : `shake`, `freeze`, `slow`, `squash`, `say` et `burst`.

## Musique vivante

Composer fabrique une boucle en cinq couches : accords, mélodie, basse, batterie et un plus. Le jeu les fait entrer avec
le danger, et passe à une autre musique en rythme.

```gdscript
Music.play("res://music/cave/cave.tres")
Music.intensity = 0.9   # 0 calme, 1 danger
Music.stinger("win")    # ou lose, surprise
```

Sans code : donne à `danger_group` le nom d'un groupe d'ennemis, et la musique les suit.

| Style | | Style | |
| --- | --- | --- | --- |
| `cartoon` | xylophone et clarinette | `folk` | danse de village |
| `kazoo` | un fier orchestre de kazoos | `space` | lent et vaste |
| `cats` | une chorale de chats | `mystery` | quelque chose est caché |
| `arcade` | vieilles consoles | `horror` | n'y va pas |
| `party` | tout le monde danse | `epic` | cors et tambours |
| `chill` | détendu | `boss` | rapide et lourd |
| `tropical`, `western` | soleil, ou poussière | `surprise` | tiré au hasard |

Dans l'onglet : choisis un style, clique sur **Une autre** jusqu'à ce que ça te plaise, déplace **Calme – Danger** pour
entendre les couches, puis **Garder**. Le même numéro donne toujours la même musique. Un fichier `.mid` l'accompagne, pour
continuer dans n'importe quel logiciel de musique. Les notes sont calculées sur ton ordinateur, sans échantillons ni
modèle : elles t'appartiennent.

`Music.on_beat()` dit si le joueur agit en rythme, et `Music.beat` est un signal : de quoi faire danser un décor.

## Sons

`make_sounds`, ou la planche de sons de l'onglet, écrit 55 bruitages : 21 pour le jeu, 8 pour les menus et 26 rigolos, du
canard au trombone triste. Chacun existe en plusieurs versions, pour qu'un son répété ne lasse pas.

## Personnages

Ajoute `mover_2d.tscn` ou `mover_3d.tscn` à une scène qui a un sol, et joue : clavier et manette sont prêts.

- `jump_height` et `jump_time` remplacent la gravité : « 150 pixels en 0,36 seconde », c'est ce que tu veux vraiment.
- `preset` : `tight`, `floaty`, `heavy` ou `slippery`.
- Un saut compte encore juste après un bord, ou juste avant le sol. Les coins n'arrêtent pas la tête.
- `jumps`, `wall_jump`, `dash_length`, et `from_above` pour un jeu vu de dessus.

## Bazar

F9 tire une des 22 surprises pour 20 secondes, puis remet tout en place.

`big_heads`, `googly_eyes`, `party_hats`, `tiny`, `giant`, `jelly`, `dance`, `moon`, `slow_motion`, `turbo`,
`duck_rain`, `confetti`, `upside_down`, `mirror`, `dizzy`, `disco`, `silent_movie`, `pixels`, `old_tv`, `chipmunk`,
`deep_voice` et `documentary`, où une voix de film animalier commente le joueur.

- `every = 45` en tire une toutes les 45 secondes, `by_vote` laisse les joueurs choisir avec les touches 1 à 3.
- `twitch_channel` laisse les spectateurs voter en écrivant 1, 2 ou 3 dans le tchat. Le jeu ne fait que lire le tchat
  public, sans compte, et seulement si tu remplis ce réglage.
- `never` liste ce que tu ne veux pas. Pour les joueurs sensibles à la lumière, mets-y `disco`.

## Clips

F8 écrit les 8 dernières secondes : une vidéo verticale, une légende, un ralenti du meilleur moment et le nom du jeu. Le
fichier va dans `user://clips`. **Rien ne quitte l'ordinateur** : c'est le joueur qui décide de le partager.

- Formats : WebP animé et AVI avec le son, sans autre logiciel. MP4 pendant que tu développes, si ffmpeg est installé ; un
  jeu publié ne lance jamais un programme qu'il trouve.
- `Clips.save("légende")` depuis un script, et `Clips.mark()` pour le moment à revoir.
- `shape` : `tall`, `wide` ou `square`. Une image est prise 15 fois par seconde, sans arrêter le jeu.

## Défi du jour

```gdscript
var luck := Challenge.random("level")        # le même pour tout le monde aujourd'hui
Challenge.finish(score, [2, 1, 0, 3])        # 0 raté, 1 presque, 2 bien, 3 parfait
Challenge.copy()                             # le résultat, prêt à coller
```

Le résultat est une ligne de carrés de couleur qui ne dévoile rien, et `card()` en fait une image. Treize trophées
récompensent des bêtises, comme ne rien faire pendant une minute.

## Voix

```gdscript
Voices.bubble($Npc, "Bonjour ! Tu as vu mon canard ?")
```

Le texte s'affiche lettre par lettre dans une bulle qui suit le personnage, et chaque nom a sa propre voix.
`Voices.say(text, "Marcel", $Label)` écrit dans ta propre boîte de dialogue. Ça baragouine : il n'y a pas de vrais mots,
donc rien à traduire ni à enregistrer.

## Pour l'IA

Le groupe d'outils est `godot-bricks` : `list_bricks`, `add_brick`, `remove_brick`, `compose_music` et `make_sounds`. Elle
n'entend pas : `compose_music` mesure le volume, les pics et le raccord de la boucle, et une personne décide si c'est bon.

## Limites

- Fait pour Godot 4.8, et essayé sous Windows. Les clips et les votes n'ont pas été essayés sous Linux, sur un téléphone ni
  sur le web.
- Les clips demandent un jeu qui dessine : `--headless` n'a pas d'image à garder.
- La musique est composée par des règles. Elle sert à un jeu fait vite, pas à remplacer un compositeur.
