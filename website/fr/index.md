---
template: home.html
title: "Quackstage · N'attends plus Godot"
description: "Une IA construit ton jeu Godot avec toi, et tu as de quoi vérifier son travail : accords, points de retour, parties cachées, contrôles, musique vivante."
hide: [navigation, toc]
home:
  motto: "N'attends plus Godot."
  line: assets/line-fr.svg
  line_width: 1422
  line_height: 416
  duck: "Le canard de Quackstage. Appuie dessus."
  quack: "Coin !"
  pitch: "Avec Quackstage, une IA construit ton jeu Godot avec toi, et tu as de quoi vérifier son travail."
  install: "Installer Quackstage"
  source: "Voir le code sur GitHub"
  small: "Gratuit, sous licence MIT. Pour Godot 4, en 2D comme en 3D, quel que soit le type de jeu."
  layers: "Couches de la musique"
  lamps: ["Accords", "Mélodie", "Basse", "Batterie", "Plus"]
  play: "Écouter"
  stop: "Arrêter"
  wait: "On s'accorde…"
  error: "Pas de son. Réessayer"
  style: "Style de la musique"
  musics:
    - { id: kazoo, name: "Kazoos" }
    - { id: horror, name: "Horreur" }
    - { id: epic, name: "Épique" }
  calm: "Calme"
  danger: "Danger"
  slider: "Danger dans le jeu"
  music: "Musique composée par Quackstage, sans échantillons. Dans ton jeu, le danger fait entrer les couches tout seul."
  acts:
    - number: "Acte I"
      title: "Tu gardes la main"
      text: "Chaque action de l'IA s'affiche dans l'éditeur. Supprimer, changer les réglages du projet ou lancer du code attend ton clic. Un bouton arrête l'IA, et les points de retour ramènent tes fichiers à un moment précédent."
      link: "Découvrir Director Studio"
      page: director-studio/
      image: images/fr/approvals.png
      alt: "Une demande de suppression attend une réponse : refuser, toujours autoriser cet outil, ou autoriser"
      width: 1346
      height: 316
      kind: q-frame
    - number: "Acte II"
      title: "« Qui a cassé mon jeu ? »"
      text: "Le Labo joue à ton jeu sans l'afficher, bien plus vite qu'en vrai. Il remonte les anciennes versions, trouve les lignes fautives, puis vérifie que le jeu marche sans elles. Il sait aussi chercher les réglages d'un niveau « gagné 60 % du temps »."
      link: "Découvrir le Labo"
      page: labo/
      image: images/fr/labo.png
      alt: "Le Labo montre la ligne qui a cassé le jeu, coins += 3, et confirme que le projet marche sans elle"
      width: 1346
      height: 272
      kind: q-frame
    - number: "Acte III"
      title: "Il trouve ce qui rate en silence"
      text: "Un fichier qui n'existe pas, un modèle troué, un endroit où le joueur reste coincé, un bouton impossible à cliquer : rien de tout cela n'affiche d'erreur. Les contrôles parcourent tout le niveau avec le vrai corps du joueur et essaient tes menus sur tous les écrans."
      link: "Découvrir les contrôles"
      page: checkup/
      image: images/fr/checks.png
      alt: "Les contrôles listent une ouverture vers le vide, une clé hors d'atteinte et un endroit sans sortie"
      width: 1346
      height: 312
      kind: q-frame
    - number: "Acte IV"
      title: "Du plaisir en un clic"
      text: "Huit briques à poser dans n'importe quel jeu : des coups qu'on ressent, des personnages qui sautent bien, une musique qui suit le danger, 55 sons, 22 surprises idiotes que des spectateurs Twitch peuvent choisir, des clips verticaux à partager, un défi du jour et des voix qui babillent. Elles restent si tu retires Quackstage."
      link: "Découvrir les briques"
      page: bricks/
      image: images/bricks/playground.jpg
      alt: "Huit moments du bac à sable : BOUM, confettis, gros yeux, pluie de canards, disco, film muet, documentaire animalier, vote"
      width: 1152
      height: 1296
      kind: q-poster
      board: "Douze des 55 sons. Vas-y."
  sounds:
    - { id: quack, name: "Coin-coin" }
    - { id: sad_trombone, name: "Trombone triste" }
    - { id: air_horn, name: "Corne de brume" }
    - { id: boing, name: "Boing" }
    - { id: fart, name: "Prout" }
    - { id: ta_da, name: "Tadam !" }
    - { id: uh_oh, name: "Oh-oh" }
    - { id: honk, name: "Pouet" }
    - { id: drum_joke, name: "Ba-doum tss" }
    - { id: laugh, name: "Rire" }
    - { id: splat, name: "Sploutch" }
    - { id: coin, name: "Pièce" }
  script:
    title: "Tu parles, elle travaille, tu vérifies"
    lines:
      - { who: "Toi", says: "Le joueur peut-il rester coincé quelque part dans ce niveau ?" }
      - { who: "L'IA", stage: "(explore le niveau avec le vrai corps du joueur)", says: "Oui. Il y a une fosse de 1,8 m où l'on entre sans pouvoir sortir, une ouverture de 2,1 m sur le vide, et la clé est hors d'atteinte." }
      - { who: "Toi", says: "Ferme l'ouverture et ajoute une sortie à la fosse. La clé, je m'en occupe." }
      - { who: "L'IA", stage: "(modifie la scène ; un point de retour a été créé avant)", says: "C'est fait. J'ai tout reparcouru : il ne reste que la clé." }
    note: "Un exemple. Les trois problèmes sont ceux de l'image de l'acte III."
  finale:
    title: "Lever de rideau"
    text: "Il te faut Godot 4, Python 3.9 ou plus récent, et une IA qui parle MCP : Claude Code, Codex, Cursor ou une autre. La première étape tient en une ligne :"
    button: "Les trois étapes suivantes"
    games: "Ce qu'il peut faire pour mon type de jeu"
---

```bash
{install}
```
