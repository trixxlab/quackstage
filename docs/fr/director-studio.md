# Director Studio

Director Studio est un panneau dans l'éditeur Godot. Il montre ce que fait l'IA, te demande ton avis avant une
action risquée, arrête l'IA en un clic et ramène le projet à un moment précédent. Il est en français quand ton
éditeur l'est, sinon en anglais.

Ouvre-le avec **Quackstage → Ouvrir Director Studio**. Il s'ouvre aussi tout seul quand l'IA attend une réponse.
Avec Godot 4.6 ou plus récent, c'est un panneau que tu peux déplacer ou détacher. Avant, il est en bas de l'éditeur.

## Le journal

Chaque demande de l'IA est une ligne : ce qu'elle fait, sur quoi, avant → après, et le résultat. La couleur donne
son niveau :

| Couleur | Niveau | Exemples |
| --- | --- | --- |
| Gris | lit le projet | arbre de la scène, erreurs, captures d'écran |
| Bleu | agit dans le jeu lancé | touches, clics, valeurs en cours de partie |
| Jaune | modifie le projet | ajouter un nœud, changer un script, enregistrer |
| Rouge | risqué | supprimer, réglages du projet, beaucoup de fichiers d'un coup, lancer du code |

Un lot prend le niveau de son étape la plus risquée. Un outil que Director Studio ne connaît pas est risqué.
Clique sur une ligne pour lire la demande entière, code compris.

## Donner son accord

**Me demander** a trois réglages, retenus pour chaque projet :

- **Jamais** : rien n'attend.
- **Avant une action risquée** (réglage de départ) : les lignes rouges t'attendent.
- **Avant chaque modification** : les lignes jaunes aussi.

La demande de l'IA attend tant que la carte est affichée, dans la limite du délai de la liaison. Passé ce délai, l'IA
apprend que tu n'as pas répondu, et la carte reste : **Autoriser le prochain essai** laisse passer une fois la même
demande. **Toujours autoriser cet outil** dure jusqu'à la fermeture de l'éditeur, et n'est jamais proposé pour les
outils qui lancent du code.

| Code | Ce que l'IA comprend |
| --- | --- |
| `-32010` | elle attend encore ta réponse, rien n'a été fait |
| `-32011` | tu as refusé |
| `-32012` | tu as arrêté l'IA |
| `-32013` | le point de retour a pris trop de temps, l'action n'a pas commencé |

Ton accord te protège des erreurs. Ce n'est pas une cage : le code que tu autorises peut faire tout ce que tu peux
faire. Les exports, les tests du projet et les compilations C# tournent hors de l'éditeur et ne sont pas retenus.

## Arrêter

**Arrêter l'IA** refuse toutes ses demandes jusqu'à ce que tu cliques sur **Reprendre**. Celles qui attendaient
reçoivent une réponse tout de suite. Dans le jeu lancé, les suites de touches s'arrêtent et les boutons que l'IA tenait
enfoncés sont relâchés. Une fonction déjà en route dans l'éditeur se termine d'abord.

## Points de retour

Un point de retour est créé quand l'IA commence à modifier le projet, après une pause dans son travail, et avant
chaque action risquée. **En créer un** le fait à la main. **Revenir ici…** montre les fichiers qui seraient remis ou
retirés, et demande avant d'y toucher. L'état présent est gardé d'abord : tu peux donc annuler un retour.

- Le retour concerne tout le projet, tes propres changements compris.
- Les scènes ouvertes sont gardées avec leurs changements non enregistrés. Le texte non enregistré de l'éditeur de
  scripts, non.
- Les fichiers de plus de 16 Mo ne sont pas gardés, sauf si la demande les nomme (alors jusqu'à 128 Mo). Le panneau
  liste ceux qu'il ne peut pas ramener.
- Les dossiers cachés, ceux qui contiennent un `.gdignore`, les liens et cet addon sont laissés de côté.
- Un point de retour ajoute 256 Mo au plus, en commençant par les petits fichiers : les scripts et les scènes
  passent avant les sons et les modèles.
- Les 40 derniers sont gardés dans `res://.godot/dcc_mcp_godot/checkpoints`, dont 12 pour le Labo. Supprimer `.godot`
  les supprime. Ils ne remplacent pas un outil de versions.

Mesuré sous Windows avec un SSD, sur 5 000 petits fichiers et 60 fichiers de 2 Mo : 3,4 s pour le premier point de
retour, 1,7 s pour les suivants. Sur un vrai jeu de 765 Mo : 7 s, puis 1 s. L'éditeur reste utilisable pendant ce temps.

## Labo

L'onglet **Labo** joue au jeu sans l'afficher, pour chercher les plantages, trouver le changement qui a cassé ou
comparer deux versions. Voir [Le Labo](labo.md).

## Contrôles

L'onglet **Contrôles** cherche les fichiers introuvables, les modèles abîmés, les trous dans les niveaux et les menus
illisibles, dit si le jeu est prêt à publier, et répare des modèles avec un Blender caché. Ce que l'IA vient de casser
passe en premier. Voir [Les contrôles](checkup.md).

## Sans personne devant l'écran

Un éditeur sans fenêtre, ou lancé avec `dcc-mcp-godot unattended`, n'a personne pour répondre : rien n'attend et aucun
point de retour n'est créé. Pour choisir toi-même, lance l'éditeur avec `DCC_MCP_GODOT_STUDIO_MODE` réglé sur `free`,
`careful` ou `strict`.

### Mode autonome avec points de retour

Définis `DCC_MCP_GODOT_STUDIO_MODE=guarded` avant de lancer Godot. Ce mode refuse sans attendre
les opérations classées risquées, le code direct dans le jeu, les demandes de contexte pour
les exports et la compilation C#. Chaque écriture classée comme telle attend un point de
retour. En cas d’erreur ou de fichier non couvert signalé, l’écriture est refusée.
Les exclusions habituelles restent applicables. Les scripts et tests du projet peuvent
toujours agir sur ta machine. Utilise une copie de travail Git dédiée.

### Débogage MCP

Dans un éditeur de test dédié, définis `QUACKSTAGE_DAP_PORT=16228` et lance Godot avec
`--editor --dap-port 16228`. Réserve ce port à cet éditeur. Démarre le jeu puis appelle
`debug_snapshot` du groupe `godot-editor` avec
`{"path":"res://main.gd","line":4,"replace_breakpoints":true,"step_over":true}`.
Choisis une ligne exécutée régulièrement. Cette opération remplace et efface les points
d’arrêt du script et transmet les variables locales à l’agent. Godot peut aussi effacer
d’autres points d’arrêt à la connexion. Le panneau affiche la demande d’autorisation,
le résultat arrive dans le client MCP. Le mode guarded refuse cette opération.

### File de tâches locale

Les assistants qui ont accès à la ligne de commande peuvent partager une file SQLite
dans `.godot/dcc_mcp_godot/tasks.sqlite3`. Ils doivent tous pointer vers le même projet.
Exemple PowerShell dans le dossier du jeu :

```powershell
dcc-mcp-godot tasks --project . add "Contrôler le menu" --resource interface
dcc-mcp-godot tasks --project . add "Vérifier le personnage" --resource gpu
$job = dcc-mcp-godot tasks --project . claim --owner agent1 | ConvertFrom-Json
if ($job.claimed) {
    dcc-mcp-godot tasks --project . renew $job.id --token $job.lease --note "Contrôle en cours"
}
dcc-mcp-godot tasks --project . list
```

Après le travail, remplace le texte par le résultat réel et l’emplacement des preuves.

```powershell
dcc-mcp-godot tasks --project . submit $job.id --token $job.lease --note "Résultat et preuves"
```

Après vérification, utilise `approve 1` ou `requeue 1` avec le bon numéro. La réservation
expire au bout de 30 minutes sans renouvellement. Le troisième abandon bloque la tâche.
Une seule tâche active par ressource. La ressource par défaut est project. Utilise des
copies de travail distinctes pour les modifications parallèles. Cette file ne lance aucun
agent, ne tue aucun processus et ne verrouille pas le GPU lui-même. Les acteurs locaux
ont les mêmes droits ; la revue est une convention de travail. Supprimer .godot efface la file.

### Suivre un appel de fonction

Dans `debug_snapshot`, remplace `step_over` par `"steps":["next","stepIn","stepOut"]`
pour suivre un appel. Tu peux demander jusqu’à cinq actions. L’agent reçoit les variables
locales à chaque arrêt. Pour sortir de la fonction, l’outil avance de 20 lignes au maximum
jusqu’à ce que la pile raccourcisse. Utilise un éditeur de test dédié et vérifie le
débogueur si la séquence s’interrompt de façon inattendue.
