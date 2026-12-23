# La grande liste

Des idées pour faire de cet adaptateur l'outil que les autres dépôts n'ont pas. Établie le 22 décembre
2026, pour Godot 4.8.

- ✅ codé dans ce dépôt
- ⭐ j'ai cherché, et je n'ai trouvé aucun outil Godot qui le fasse. Cela ne prouve pas qu'il n'existe pas.
- 🔸 existe en partie ailleurs, le lien dit où
- sans signe : pas vérifié

## 1. Le Labo

1. ✅⭐ **Qui a cassé ?** Rejoue les anciens points de retour, trouve la ligne fautive et vérifie par contre-épreuve.
2. ✅⭐ **Effet domino.** Joue la même partie sur deux versions et liste ce qui diffère, image par image.
3. ✅⭐ **Gardien.** Rejoue le jeu après chaque changement de l'IA et désigne celui qui casse.
4. ✅🔸 **Tournoi de variantes.** Classe des réglages ou des bouts de code sans toucher au projet ([godot-playtest-harness](https://github.com/bshare/godot-playtest-harness) compare des réglages).
5. ✅🔸 **Commandes minimales.** Réduit une partie aux seules touches qui font planter ([Frame Witness](https://itch.io/t/7840899/tool-frame-witness-trim-a-godot-bug-replay-not-the-bug)).
6. ⭐ **Qui a ralenti ?** La même recherche, mais sur le temps de calcul par image.
7. **Qui a changé l'image ?** La même recherche sur le rendu : « depuis quand ce mur est-il noir ? »
8. **Remonter dans Git.** Chercher dans les commits, pas seulement dans les 40 derniers points de retour.
9. **Réparation prouvée.** L'IA propose plusieurs corrections, le Labo garde la plus petite qui passe partout.
10. **Autopsie.** Au plantage, montrer les valeurs qui ont bougé pendant les deux dernières secondes.
11. **Partie gagnée, partie perdue.** Comparer deux parties et trouver le moment où tout bascule.
12. **Le Labo en C#.** Compiler chaque version à part pour pouvoir la jouer.
13. **Le Labo sur GitHub.** Commenter chaque proposition de code avec la ligne coupable et ses effets.
14. **Fichier `.labo`.** Un petit fichier à envoyer : l'autre personne l'ouvre et voit le même bug.

## 2. Le mode brouillon

15. **Jouer avant d'accepter.** Les changements de l'IA restent à côté du projet. Tu joues le brouillon, puis tu gardes ou tu jettes. Le Labo sait déjà jouer une version sans l'installer.
16. **Deux IA, un vainqueur.** Chacune propose sa version, tes règles les départagent, tu choisis.
17. **Retirer une seule idée.** Enlever un changement d'hier en gardant ceux d'après, puis vérifier que le jeu tient.
18. **Garder un morceau.** Accepter le saut et refuser le reste, ligne par ligne, en le jouant à chaque fois.
19. **Et si ?** Une fenêtre du jeu actuel et une du brouillon, avec les mêmes touches.

## 3. Des joueurs automatiques qui servent à quelque chose

20. **Bot curieux.** Préfère ce qu'il n'a jamais vu, au lieu d'appuyer au hasard.
21. ⭐ **Carte des zones jamais atteintes.** Le niveau colorié selon les passages du bot.
22. 🔸 **Coincé !** Repérer les situations sans issue ([Aura Autopilot](https://hackernoon.com/aura-autopilot-review-i-tested-the-ai-game-testing-agent-and-it-found-every-bug) signale un écran bloqué).
23. **Passe-muraille.** Un bot pousse contre tous les murs et liste les trous dans les collisions.
24. **Bot qui te ressemble.** Il apprend de tes parties enregistrées.
25. **Caractères.** Le pressé, le prudent, celui qui casse tout : trois bots, trois bilans.
26. **Qwen joue.** Ton modèle local choisit les actions, sans rien envoyer sur Internet.
27. **Le jeu peut-il être fini ?** Chercher un chemin gagnant et le garder comme test.
28. **Triche.** Un bot cherche les raccourcis et les façons de gagner sans jouer.
29. **Huit heures en quelques minutes.** Trouver les fuites de mémoire et les nœuds qui s'accumulent.
30. **Coupure de courant.** Fermer le jeu n'importe quand, le relancer, vérifier la sauvegarde.
31. 🔸 **Vieilles sauvegardes.** Les charger dans la nouvelle version et jouer avec ([Save Shape Check](https://store.godotengine.org/asset/karrden/godot-save-shape-check/) contrôle la structure, pas la partie).
32. ⭐ **Désaccord en ligne.** Plusieurs joueurs cachés, du retard réseau, et l'image exacte où ils ne voient plus la même chose ([netfox](https://foxssake.github.io/netfox/latest/netfox.extras/guides/network-simulator) simule le retard).

## 4. Le jeu marche-t-il partout ?

33. **30, 60, 144 images par seconde.** Jouer la même partie aux trois vitesses et trouver le code qui en dépend.
34. **Puis-je changer de Godot ?** Jouer le même jeu sur deux versions du moteur et lister les différences.
35. **Cette extension est-elle sûre ?** Le même essai avant et après la mise à jour d'un addon.
36. **L'export est-il fidèle ?** Comparer le jeu exporté et celui de l'éditeur.
37. **Petit ordinateur.** Limiter processeur et mémoire, puis trouver ce qui rame en premier.
38. **Manette, clavier, tactile.** Vérifier que tout le jeu se termine avec chacun.
39. 🔸 **Toutes les langues, tous les écrans.** Textes coupés et boutons hors cadre ([Beckett](https://forum.godotengine.org/t/beckett-zero-sidecar-mcp-server-for-godot-4-2-the-ai-sees-and-optionally-playtests-your-game/141177), [Mobile UI Doctor](https://pypi.org/project/godot-mobile-ui-doctor/)).
40. 🔸 **Lisible par tous.** Contraste, daltonisme, taille des textes, mesurés pendant une vraie partie ([Contrast Audit Lite](https://store.godotengine.org/asset/theidlehands/contrast-audit-lite/)).

## 5. L'équilibrage

41. ⭐ **Réglage automatique.** « Je veux 60 % de victoires » : le Labo essaie des centaines de réglages et propose ([godot-autosim](https://godotengine.org/asset-library/asset/5002) mesure, sans chercher).
42. **Quel réglage compte ?** Classer les variables selon leur effet réel sur la partie.
43. **Réglages morts.** Lister ceux qui ne changent rien.
44. **Courbe de difficulté.** Où les bots meurent, niveau par niveau.
45. **Tous contre tous.** Un tableau des armes, des classes ou des cartes, avec les trop fortes en rouge.
46. **Argent du jeu.** Voir l'économie après dix heures, avant qu'un joueur ne la casse.
47. **Butin honnête.** Comparer les chances affichées et les chances réelles.

## 6. Mesurer les sensations

48. ⭐ **Fiche de saut.** Hauteur, durée, tolérance au bord : des chiffres, et une cible à atteindre.
49. ⭐ **Temps de réponse.** Nombre d'images entre la touche et le premier effet visible.
50. **Actions muettes.** Les coups, clics et ramassages sans son ni effet.
51. **Caméra qui donne mal au cœur.** Secousses, rotations brusques, zones mortes.
52. **Où est mon personnage ?** Les moments où il se confond avec le décor.
53. **Trop de bruit.** Les instants où trop de sons ou d'effets se superposent.
54. **Copie cette sensation.** Décrire un saut de référence, laisser le Labo trouver les réglages.

## 7. Garder la main sur l'IA

55. ✅ **Director Studio.** Voir, autoriser, arrêter, revenir en arrière.
56. ⭐ **Pourquoi cette ligne ?** Un clic sur une ligne : quelle demande l'a écrite, et quand.
57. **Règles du jeu.** « Le héros ne peut jamais avoir plus de 3 cœurs » : le gardien vérifie à chaque changement.
58. **Zones interdites.** Un cadenas sur un fichier, une scène ou un nœud.
59. **Budget.** Au-delà de tant de lignes ou de fichiers, l'IA doit demander.
60. **Avant / après en image.** Sur chaque demande d'accord, une photo des deux.
61. **Prouve-le.** L'IA ne peut annoncer « c'est réparé » qu'avec une partie qui le montre.
62. **Résumé du soir.** Ce qui a changé, ce qui reste fragile, ce qui attend ton avis.
63. **Carnet de décisions.** Les choix faits ensemble, relus par l'IA à chaque nouvelle séance.
64. **Relais local.** Qwen prend les petites tâches, l'autre IA les grandes, sous le même contrôle.
65. **Plusieurs IA.** Une couleur chacune, et aucune collision sur un même fichier.

## 8. Scènes, images et sons

66. **Blender en direct.** Modifier un modèle et le voir dans la scène de jeu, avec son éclairage.
67. **Fichiers inutiles, pour de vrai.** Ceux qu'aucune partie n'a jamais chargés.
68. **Décor aléatoire garanti.** Générer mille niveaux et ne garder que ceux qui peuvent être finis.
69. **Lumière sous contrôle.** Zones trop sombres ou brûlées, mesurées le long d'une partie.
70. **Coût d'une scène.** Ce que chaque nœud coûte vraiment, en le retirant et en rejouant.
71. **Bande-annonce automatique.** Repérer les meilleurs moments des parties et les filmer.
72. **Photos de boutique.** Les mêmes scènes, dans chaque langue et chaque format.

## 9. Une application à part, Windows et Linux

73. **Fenêtre unique.** Tous tes projets, toutes tes IA, sans ouvrir Godot.
74. 🔸 **Le bug en une touche.** Garder en permanence la dernière minute ; une touche l'envoie au Labo ([Godot MCP Pro](https://y1uda.itch.io/godot-mcp-pro/devlog/1869046/124-record-a-bug-fix-it-replay-the-same-input) enregistre et rejoue).
75. **La nuit au travail.** Le Labo joue pendant que tu dors et prépare un rapport.
76. **Vieux PC utile.** Une deuxième machine joue les parties cachées.
77. **Accord depuis le téléphone.** Répondre à une demande risquée sans être devant l'écran.
78. **Installation en un clic.** Sans Python ni ligne de commande.

## 10. Comprendre son jeu

79. **Qui appelle qui ?** Les signaux et fonctions vraiment utilisés pendant une partie, dessinés.
80. **Raconte la partie.** Un récit en français : « à 12 s, le joueur perd un cœur ; la porte s'ouvre ».
81. **Pourquoi est-ce arrivé ?** Remonter d'une valeur à la ligne qui l'a changée.
82. **Code jamais joué.** Les fonctions qu'aucune partie n'a atteintes.
83. **Visite guidée.** L'IA explique un projet inconnu en le faisant jouer.

## Dans quel ordre ?

1. **Mode brouillon** (15) : le plus utile au quotidien, et la technique est prête.
2. **Trois vitesses d'image et deux versions de Godot** (33, 34) : peu de travail avec l'effet domino.
3. **Le bug en une touche** (74), puis **Pourquoi cette ligne ?** (56).
4. **Qui a ralenti ?** (6) et **Git** (8).
5. **Bot curieux et carte des zones** (20, 21), base du réglage automatique (41).
