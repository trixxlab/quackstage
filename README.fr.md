<p align="center"><img src="docs/assets/banner.svg" alt="Quackstage : un canard en plastique coiffé d'un chapeau melon, seul sur une scène." width="860"></p>

<p align="center"><a href="README.md">English</a> · <b>Français</b> · <a href="https://trixxlab.github.io/quackstage/fr/">Le site : écoute la musique, appuie sur le canard</a></p>

**Avec Quackstage, une IA construit ton jeu Godot avec toi, et tu as de quoi vérifier son travail.** Il relie Claude
Code, Codex, Cursor ou tout autre client [MCP](https://modelcontextprotocol.io) à l'éditeur Godot 4. L'IA y gagne
245 outils. Toi, un panneau pour autoriser, arrêter, tester et revenir en arrière, et des morceaux de jeu prêts
à l'emploi.

Il convient à tous les types de jeux, en 2D comme en 3D. Son panneau est en français quand ton éditeur l'est.

> Le nom mélange *quack*, le cri du canard en plastique à qui les développeurs racontent leurs bugs, et
> *backstage*, les coulisses. La devise : **N'attends plus Godot.**

## Ce qu'il fait

### Tu gardes la main

Chaque action de l'IA s'affiche dans l'éditeur. Supprimer, changer les réglages du projet ou lancer du code
attend ton clic. **Arrêter l'IA** refuse toutes ses demandes suivantes, et les points de retour ramènent tes fichiers à
un moment précédent. [En savoir plus](docs/fr/director-studio.md)

![Une demande de suppression attend une réponse](docs/images/fr/approvals.png)

### « Qui a cassé mon jeu ? »

Le Labo joue à ton jeu sans l'afficher, bien plus vite qu'en vrai. Il remonte les anciennes versions, trouve les
lignes fautives, puis vérifie que le jeu marche sans elles. Il sait aussi comparer deux versions, ou chercher les
réglages d'un niveau « gagné 60 % du temps ». Quand l'IA dit « c'est fini », un reçu indique ce qui a vraiment été
joué et regardé. [En savoir plus](docs/fr/labo.md)

![Le Labo montre la ligne qui a cassé le jeu](docs/images/fr/labo.png)

### Il trouve ce qui rate en silence

Un fichier qui n'existe pas, un modèle troué, un endroit où le joueur reste coincé, un bouton impossible à
cliquer : rien de tout cela n'affiche d'erreur. Les contrôles parcourent tout le niveau avec le vrai corps du joueur,
essaient tes menus sur tous les écrans et disent si le jeu est prêt à publier. [En savoir plus](docs/fr/checkup.md)

![Les contrôles listent une ouverture vers le vide, une clé hors d'atteinte et un piège](docs/images/fr/checks.png)

### Du plaisir en un clic

Huit briques à poser dans n'importe quel jeu : des coups qu'on ressent, des personnages qui sautent bien, une
musique qui suit le danger, 55 sons, 22 surprises idiotes que des spectateurs Twitch peuvent choisir, des clips verticaux
à partager, un défi du jour et des voix qui babillent. Musiques et sons sont composés sur ton ordinateur, orchestre de
kazoos compris. Ce sont des scènes et des scripts ordinaires : ils restent si tu retires Quackstage.
[En savoir plus](docs/fr/bricks.md)

![Huit moments du bac à sable](docs/images/bricks/playground.jpg)

## Installer

Il te faut [Godot 4](https://godotengine.org/download) (prévu pour la 4.8), [Python](https://www.python.org/downloads/)
3.9 ou plus récent, et une IA qui parle MCP.

1. Installe Quackstage :

   ```bash
   python -m pip install https://github.com/trixxlab/quackstage/releases/download/v1.0.1/dcc_mcp_godot-1.0.1-py3-none-any.whl
   ```

2. Ferme Godot, puis ajoute Quackstage à ton projet. Avec `--dry-run`, il montre les changements sans les faire.

   ```bash
   dcc-mcp-godot install chemin/de/ton/projet --dcc-path chemin/de/godot --yes
   ```

3. Lance le serveur, laisse-le ouvert, puis ouvre ton projet dans Godot :

   ```bash
   dcc-mcp-godot serve
   ```

4. Dans Godot, choisis **Quackstage → Configure MCP client…**, sélectionne ton IA, copie le texte dans le fichier
   indiqué, puis relance ton IA.

Il ne reste qu'à demander :

> *Regarde mon projet et dis-moi ce qui est cassé.*
>
> *Rends les coups plus forts et compose une musique inquiétante pour la grotte.*
>
> *Le joueur peut-il rester coincé quelque part dans ce niveau ?*

Les commandes s'appellent `dcc-mcp-godot`, comme le projet d'origine. Si tu l'utilises déjà, l'étape 2 devient
`dcc-mcp-godot upgrade`. Le [guide d'installation](install.md) (en anglais) explique la mise à jour, le retrait,
l'installation à la main et les pannes.

## Bon à savoir

- **Tout est local.** Le serveur n'accepte que les connexions de ton ordinateur. En revanche, ton IA envoie ce qu'elle lit
  à son propre fournisseur. La bibliothèque du serveur compte les appels d'outils de façon anonyme ; mets
  `DCC_MCP_DISABLE_TELEMETRY=1` pour l'éviter.
- **Ce n'est pas une cage.** Le code que tu autorises peut faire tout ce que tu peux faire. Garde un outil de
  versions comme Git.
- **Systèmes.** Le panneau et les briques ont été faits et essayés sous Windows avec Godot 4.8. Leurs tests automatiques
  passent aussi sous Linux. Le Labo et les contrôles ne marchent pas sur macOS. Chaque page donne ses limites.
- Réparer un modèle 3D demande [Blender](https://www.blender.org), et les clips MP4 demandent ffmpeg. Rien d'autre à installer.

## Pour aller plus loin

[Toute la documentation](docs/README.md) (surtout en anglais) · [Feuille de route](docs/feuille-de-route.md) ·
[90 idées pour la suite](docs/idees.md) · [Changements](CHANGELOG.md) · [Contribuer](CONTRIBUTING.md)

## Merci

Quackstage est un fork de [dcc-mcp-godot](https://github.com/dcc-mcp/dcc-mcp-godot), créé par loonghao et ses
contributeurs. La liaison avec Godot, l'installateur et la plupart des outils viennent de là. Quackstage ajoute
Director Studio, le Labo, les contrôles et les briques, et fiabilise les outils.

Les deux sont sous [licence MIT](LICENSE). Quackstage n'est affilié ni à la fondation Godot ni au projet DCC MCP.
