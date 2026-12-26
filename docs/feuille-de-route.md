# Feuille de route : la boîte à outils complète pour Godot

Proposée le 24 décembre 2026, pour Godot 4.8, et **validée le même jour**, avec la priorité au son, au plaisir de
jeu et au rire. Fait depuis : une partie de la phase 0, les particules, la [première série de
briques](bricks.md) et la première version publique, Quackstage 1.0.

## Le but

Donner à n'importe qui, avec ou sans IA, tout ce qu'il faut pour créer **n'importe quel type de jeu** dans
Godot, beau et rapide : un jeu de stratégie, un monde de cubes, une exploration spatiale, un jeu de rôle.

Ce dépôt ne contiendra **aucun jeu**. Il contient de quoi en faire.

## Comment ça marche

| Étage | C'est quoi | Exemple |
| --- | --- | --- |
| **Brique** | Une fonction réutilisable, indépendante des autres | Terrain, inventaire, météo |
| **Recette** | Un point de départ pour un genre : les bonnes briques, déjà branchées, en formes grises | « Monde de cubes » |
| **Preuve** | Le Labo et les Contrôles vérifient que ça marche, et le banc d'images que c'est fluide | « 142 images par seconde » |

Quatre règles valent partout :

1. **Trois façons de s'en servir** : demander à l'IA, cliquer dans Director Studio, ou modifier à la main.
2. **Rien d'enfermé.** Le résultat est fait de scènes et de scripts Godot ordinaires. Il marche même si l'on
   retire l'extension.
3. **Réutiliser avant de réécrire.** Quand une bonne extension libre existe, on la branche. On écrit ce qui manque.
4. **Peu d'outils, mais puissants.** Le dépôt en a déjà 246. Une brique en ajoute 2 à 4, chargés seulement quand
   on en a besoin, sinon l'IA s'y perd.

Une brique est **finie** quand elle a : son outil, son bouton, son contrôle automatique, sa page avec image, son
exemple, et son coût mesuré sur un PC connu.

## Où on en est vraiment

| Domaine | Aujourd'hui | Niveau |
| --- | --- | --- |
| Tester, comparer, équilibrer, contrôler | Le Labo et les Contrôles | Très bon |
| Garder la main sur l'IA | Accords, points de retour, arrêt | Très bon |
| Scènes, nœuds, scripts, animations | Complet, mais élément par élément | Bon |
| Effets de combat et feu | Quelques effets soignés | Moyen |
| Lumière et matériaux 3D | Une lumière, un matériau à la fois | Faible |
| Interfaces | Un thème, réglage par réglage | Faible |
| Particules | 10 effets, en 2D et en 3D | Bon |
| Sensations, personnages, musique, sons | 8 briques, 14 styles de musique, 55 sons | Bon |
| À partager et pour rire | Clips, défi du jour, 22 surprises, votes Twitch | Bon |
| Terrain, cubes, planètes, eau, végétation, météo | Rien | Absent |
| Inventaire, dialogues, sauvegarde, réseau, foules | Rien | Absent |

Deux défauts trouvés en préparant cette page, réparés depuis : une particule 3D créée par l'outil était invisible, car
aucune forme ne lui était donnée, et son réglage « feu » partait vers le bas à 60 m/s.

## Les phases

Taille : 🟢 petite, 🟡 moyenne, 🔴 grosse. Chaque phase se termine par un essai que tu fais toi-même et par ton
accord pour la suivante.

### Phase 0. Les fondations 🟡

| | Quoi | Fini quand |
| --- | --- | --- |
| 0.1 | Enregistrer dans Git le travail déjà fait | Un commit local, tests réussis |
| 0.2 | Réparer les défauts connus : particules 3D, `reload_plugin` | Un test échoue avant et passe après |
| 0.3 | **Banc d'images** : un vrai rendu, un trajet de caméra fixe, des photos et le temps de chaque image | Deux mesures de la même scène se ressemblent |
| 0.4 | **Catalogue de briques** : version fixe, licence, taille, accord avant téléchargement, retrait propre | Installer puis retirer laisse le projet comme avant |
| 0.5 | Essais dans un vrai Linux | Les mêmes essais que sous Windows |

Le banc d'images vient en premier : aujourd'hui les parties cachées ne dessinent rien, donc on ne peut prouver ni
la beauté ni la vitesse.

### Phase 1. L'image 🔴

| | Quoi | Ce que ça change |
| --- | --- | --- |
| 1.1 | **Matériaux PBR** : bibliothèques libres, matériaux calculés, ou créés par ComfyUI sur ton PC | Roche, sable, métal, tissu complets, sans raccord visible |
| 1.2 | **Surfaces avancées** : mélange par relief, falaises sans étirement, anti-répétition, mouillé, neige, usure | Ce qui fait la différence entre « plat » et « vrai » |
| 1.3 | **Ambiances** : soleil, ciel, brume, ombres et lumière indirecte réglés ensemble | « Aube brumeuse » en une phrase, comparée en photo |
| 1.4 | **Particules refaites** : feu, fumée, explosion, pluie, neige, poussière, eau, magie, étincelles, réacteur | Des effets à plusieurs couches, avec lumière et traînées |
| 1.5 | **Chef d'orchestre d'effets** : enchaîner plusieurs émetteurs, un son et une secousse dans le temps | Une explosion entière en un seul nœud |
| 1.6 | **Qualité automatique** : bas, moyen, élevé, choisis selon le PC du joueur | Le même jeu tourne partout au mieux |

Pour chaque effet, le banc vérifie qu'on le **voit** vraiment, combien il coûte, et qu'il ne provoque pas d'à-coup
la première fois.

### Phase 2. Les interfaces 🔴

| | Quoi | Ce que ça change |
| --- | --- | --- |
| 2.1 | **Styles complets** : couleurs, polices, espacements et tous les états d'un bouton, d'un coup | Fini l'aspect gris par défaut |
| 2.2 | **Composants prêts** : menu, options, pause, barres, minicarte, inventaire, dialogue, bulles, alertes | Assembler au lieu de recommencer |
| 2.3 | **Clavier, manette et tactile** reliés tout seuls, avec les bons symboles de touches | Un défaut vu sur l'écran titre d'un vrai jeu |
| 2.4 | **Tous les écrans** : du téléphone à l'ultra-large, avec des textes qui s'allongent | Déjà vérifiable avec `check_interface` |
| 2.5 | **Animations d'interface** qui ne cassent pas la mise en page | Un menu vivant |
| 2.6 | **Interface dans le monde** : noms, barres de vie, dégâts, par centaines | Pour la stratégie et le jeu de rôle |
| 2.7 | **Langues et accessibilité** : taille du texte, contraste, daltonisme, sous-titres | Jouable par tous |
| 2.8 | **D'une image à une interface** : l'IA lit une maquette, construit, puis compare | Partir d'un simple dessin |

### Phase 3. Le dépôt, le site et la documentation 🟡

C'est la **première version publique**. Elle vient ici pour avoir de belles choses à montrer, et chaque phase
suivante ajoute ses pages.

**Le dépôt**
- ✅ Un nom et un logo à nous. La [page presse de Godot](https://godotengine.org/press/) interdit d'utiliser son
  logo pour représenter un autre projet.
- ✅ Une copie propre, sans données personnelles.
- ✅ La mention claire de l'origine : le projet [dcc-mcp-godot](https://github.com/dcc-mcp/dcc-mcp-godot), sous
  licence MIT, dont il faut garder le texte.
- ✅ Installation en deux commandes, versions numérotées, guide pour contribuer.
- Modèles de signalement.

**Le site**, en français et en anglais : ✅ [en ligne](https://trixxlab.github.io/quackstage/fr/)

| Page | Contenu |
| --- | --- |
| Accueil | Ce que ça fait, en images |
| Démarrer | Installé et utile en 5 minutes |
| Par type de jeu | « Je veux faire un monde de cubes » : quelles briques, dans quel ordre |
| Briques | Toutes sur une page : exemple, réglages, limites (une page chacune quand il y en aura plus) |
| Outils | Créée à partir du code, donc toujours à jour |
| Chiffres et limites | Les mesures, avec le PC et la méthode, et ce que ça ne fait pas, dit franchement |

Hébergement : [GitHub Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits)
(1 Go de site, 100 Go de trafic par mois). Outil : [Zensical](https://github.com/zensical/zensical), car
[MkDocs Material](https://squidfunk.github.io/mkdocs-material/) s'arrête le 5 mai 2027 et le recommande.

### Phase 4. Les mondes 🔴

| | Quoi | Base prévue |
| --- | --- | --- |
| 4.1 | **Terrain naturel** : érosion, falaises, rivières, plateaux, peinture automatique, jusqu'à 65 km de côté | Terrain3D + notre générateur |
| 4.2 | **Monde de cubes** : morceaux infinis, creuser, poser, cavernes, biomes, sauvegarde | Voxel Tools + nos réglages |
| 4.3 | **Espace** : distances énormes sans tremblement, planètes où l'on atterrit, atmosphères, orbites, étoiles | À écrire, en partant d'un exemple libre |
| 4.4 | **Végétation et objets** posés selon la pente, l'altitude et l'humidité, simplifiés au loin | À écrire |
| 4.5 | **Eau** : océan, lac, rivière, rivage, flottaison | Swell si sa licence convient, sinon à écrire |
| 4.6 | **Ciel et météo** : jour et nuit, nuages, pluie, neige, saisons | À écrire |
| 4.7 | **Lieux construits** : donjons, bâtiments, villes, routes, toujours possibles à terminer | À écrire, vérifié par l'explorateur |
| 4.8 | **Chargement par morceaux** : un grand monde sans écran de chargement ni à-coup | À écrire |

Tout part d'une graine : le même nombre redonne le même monde. Les retouches à la main survivent à une nouvelle
génération.

### Phase 5. Les systèmes de jeu 🔴

| | Quoi | Base prévue |
| --- | --- | --- |
| 5.1 | **Personnages** : première et troisième personne, vue de dessus, de côté, nage, escalade | À écrire |
| 5.2 | **Caméras** : suivi, stratégie, cinématique, écran partagé | Phantom Camera, déjà intégré |
| 5.3 | **Véhicules et vol** : voiture, bateau, avion, vaisseau | À écrire |
| 5.4 | **Combat** : dégâts, projectiles, recul, zones touchées | À écrire |
| 5.5 | **Inventaire, objets, fabrication, commerce** | À écrire |
| 5.6 | **Dialogues et quêtes** | Dialogue Manager |
| 5.7 | **Comportements** : patrouille, poursuite, fuite, travail | LimboAI |
| 5.8 | **Foules et armées** : des centaines de personnages animés, déplacements de groupe, brouillard de guerre | À écrire |
| 5.9 | **Construction** : grille, placement, production, ressources | À écrire |
| 5.10 | **Sauvegarde** qui survit aux mises à jour du jeu | À écrire |
| 5.11 | **Multijoueur** : hôte, prédiction, reconnexion | netfox |
| 5.12 | **Son vivant** : musique qui suit l'action, échos selon le lieu, bruits de pas selon le sol | À écrire |
| 5.13 | **Turbo** : confier les gros calculs à la carte graphique ou à plusieurs cœurs, seulement si la mesure le justifie | À écrire |

### Phase 6. Les recettes 🟡

Une recette n'est pas un jeu : c'est un départ en formes grises, qui se lance, avec les bonnes briques branchées.
Le Labo y joue pour prouver qu'elle marche.

| Recette | Monde | Systèmes principaux |
| --- | --- | --- |
| Stratégie en temps réel | Terrain | Armées, construction, caméra haute, minicarte |
| Monde de cubes | Cubes | Fabrication, inventaire, survie |
| Exploration spatiale | Espace | Vol, planètes, commerce |
| Tir première ou troisième personne | Terrain ou bâtiments | Combat, comportements |
| Jeu de rôle | Terrain, donjons | Quêtes, dialogues, inventaire |
| Survie | Terrain, météo | Fabrication, sauvegarde |
| Plateforme 2D et 3D | Niveaux | Personnage, caméra |
| Course | Routes | Véhicules, écran partagé |
| Gestion et parc | Terrain plat | Construction, foules, économie |
| Horreur et enquête | Bâtiments | Ambiances, son, comportements |
| Rogue-lite | Donjons | Combat, équilibrage par le Labo |
| Défense de tours | Terrain | Construction, foules |
| Réflexion et narration | Libre | Dialogues, interfaces |

Avec l'IA, on pourra mélanger : « un monde de cubes, mais sur une planète ».

### Phase 7. La version 1.0 🟡

Relecture complète, essais par des personnes extérieures, toutes les pages en deux langues, vidéo de
démonstration, annonce.

## Pourquoi cet ordre

1. Sans banc d'images, on ne prouve rien.
2. L'image et les interfaces servent à **tous** les jeux. Les mondes servent à certains.
3. Publier tôt permet d'avoir des avis avant les plus gros travaux.
4. Les recettes viennent en dernier, car elles assemblent tout le reste.

## Les extensions prévues

Vérifiées le 24 décembre 2026 sur leur page. Chacune sera essayée sous 4.8 avant d'être retenue, et chaque
téléchargement demandera ton accord.

| Extension | Pour | Licence | Godot | À surveiller |
| --- | --- | --- | --- | --- |
| [Terrain3D 1.1](https://github.com/TokisanGames/Terrain3D/releases) | Terrain | [MIT](https://www.godotengine.org/asset-library/asset/5572) | 4.5 à 4.8 | Chargement par morceaux annoncé pour la 1.2 |
| [Voxel Tools 1.7](https://github.com/Zylann/godot_voxel) | Cubes | MIT | 4.5 et plus | Version extension peu testée, selon son auteur |
| [LimboAI 1.9](https://github.com/limbonaut/limboai) | Comportements | MIT | 4.8 | |
| [Dialogue Manager 4](https://github.com/nathanhoad/godot_dialogue_manager) | Dialogues | MIT | 4.6 et plus | |
| [netfox](https://github.com/foxssake/netfox) | Multijoueur | MIT | 4.x | Compatibilité 4.8 à essayer |
| [Swell](https://forum.godotengine.org/t/swell-a-free-water-system-for-godot-4-7-2-some-4-8-features/146916) | Eau | Pas trouvée | 4.7.2 et plus | Avant-première |
| [Planète par morceaux](https://www.godotengine.org/asset-library/asset/4942) | Planètes | MIT | 4.3 | Un exemple pour apprendre |
| [Comfy Tatami](https://blog.comfy.org/p/comfy-tatami-open-weight-pbr-material) | Matériaux par IA | Apache-2 | sans objet | Mémoire graphique nécessaire inconnue |

## Ce qu'on ne pourra pas promettre

- **Égaler Unreal en tout.** Godot n'a pas d'équivalent de Nanite, et
  [ses priorités](https://godotengine.org/priorities/) n'en parlent pas. On compense par la simplification au loin,
  le regroupement et les bons réglages.
- **Des planètes à l'échelle réelle sans effort.** Il faut soit
  [recompiler Godot](https://docs.godotengine.org/en/stable/tutorials/physics/large_world_coordinates.html), soit
  déplacer le monde autour du joueur. C'est la seconde voie qui est prévue.
- **Le plus beau rendu partout.** Le navigateur et les vieux téléphones auront une version allégée.
- **Les consoles.** Leur accès dépend de contrats que ce dépôt ne peut pas fournir.
- **Le bon goût.** On peut mesurer une répétition ou un texte illisible. Dire que c'est beau reste ton rôle.

## Ce qu'il faudra décider

Aucune de ces décisions ne bloque les phases 0 à 2.

| Décision | Ma proposition | Avant |
| --- | --- | --- |
| Nom public | Garder « Director Studio », sans « Godot » dans le logo | Phase 3 |
| Licence | Rester en MIT, comme l'original | Phase 3 |
| Compte GitHub | Tu te connectes toi-même, ce PC n'est relié à aucun compte | Phase 3 |
| Dépôt | Privé d'abord, public quand tu l'as relu | Phase 3 |
| Godot minimum | 4.8 pour les nouvelles briques, 4.4 pour le reste | Phase 1 |

## Suivi du lot expérimental du 26 décembre 2026

- Débogage GDScript par arrêt ciblé, lecture de la pile et des variables, pas suivant dans
  la CLI et le groupe MCP godot-editor. Les points d’arrêt existants ne sont pas restaurés.
- Contrôle facultatif des pixels et des parties par work_receipt. Historique des résumés,
  mode guarded et recherche de régression Git en ligne de commande.
- File de tâches SQLite pour les agents déjà démarrés, avec renouvellement et reprise.
- [Guide des commandes de production](production-fr.md) pour le lancement des agents,
  les assets locaux, les mesures graphiques, les tests ciblés et les séquences DAP.
- Godot 4.8 sous Linux a permis de vérifier en direct l’entrée dans une fonction GDScript,
  la lecture des variables, le retour à l’appelant et la reprise de l’historique après
  redémarrage. Le débogueur reste limité à des séquences courtes.
- Les sondes GUT et gdUnit4 vérifient la sélection du test lié au changement, puis le
  retour à la suite complète en présence d’un fichier inconnu.
- Le banc d’images compare plusieurs lancements d’une scène fixe. Essais de rendu
  logiciel sous Linux avec Mesa llvmpipe. Les mesures sur carte graphique dédiée,
  le trajet de caméra automatisé et les modèles IA locaux restent à valider ou compléter.
