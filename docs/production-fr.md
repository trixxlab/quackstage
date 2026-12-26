# Quackstage · essais locaux sous Windows

Cette branche expérimentale garde le numéro de paquet 1.1.0. Dans le dossier du kit extrait,
utilise PowerShell et une installation isolée pour éviter de remplacer ta version courante.

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install .\dcc_mcp_godot-1.1.0-py3-none-any.whl
$q = (Resolve-Path .\.venv\Scripts\dcc-mcp-godot.exe).Path
& $q director --help
Set-Location C:\Jeux\MonProjet
```

Remplace les chemins par les tiens. Lance uniquement du code et des projets de confiance.
Les commandes ci-dessous fonctionnent depuis le dossier contenant project.godot.
Le kit contient aussi les sources complètes dans Sources.zip. Le script Publier-branche.cmd
sert uniquement à publier la branche avec Git pour Windows et ton compte GitHub.
Il ne fusionne rien et ne force aucune mise à jour.

## Déléguer plusieurs tâches

Le projet doit être à la racine d'un dépôt Git, avec les fichiers utiles commités et
.godot/ ignoré. Un agent reçoit une copie de HEAD, sans fichiers locaux non suivis,
sans sous-modules initialisés. Les clones isolent les changements mais les programmes ont
tes droits, ton réseau et tes variables d'environnement. Les services IA peuvent facturer les essais.
Ne confie pas de secrets aux tâches. Préfère des exécutables natifs aux scripts .cmd.

Crée C:/QS/agents.json hors du projet avec les exécutables installés chez toi.
Cet exemple utilise deux agents et un contrôle de démarrage. Ajoute de vrais tests de jeu
dans checks avant de valider un patch.

```json
{
  "agents": [["codex","exec","{prompt}"],["claude","-p","{prompt}"]],
  "checks": [["godot","--headless","--path",".","--import"]],
  "seconds": 900
}
```

```powershell
& $q tasks --project . add "Corriger le menu et écrire un test" --resource interface
& $q tasks --project . add "Vérifier la scène du héros et corriger son pivot" --resource gpu
& $q director --project . --config C:/QS/agents.json --limit 4 --watch
```

Une commande par agent disponible. Commence avec un seul pour limiter la RAM.
Les tâches qui partagent une ressource sont sérialisées. La limite compte les tentatives.
Sans --watch, le directeur sort quand il n'a plus de travail disponible.
Avec --watch, il peut attendre indéfiniment de nouvelles tâches. Trois échecs bloquent la tâche.
Depuis un deuxième terminal à la racine du jeu, crée le fichier STOP pour arrêter le traitement.
Supprime-le avant un redémarrage.

```powershell
New-Item .godot/dcc_mcp_godot/STOP -ItemType File
```

Consulte les notes avec la commande tasks --project . list. Dans .godot/dcc_mcp_godot/runs,
chaque essai conserve le commit de départ, les logs et la copie de travail. Inspecte changes.patch,
puis lance git apply --check suivi de git apply sur le chemin du patch choisi. Teste le résultat,
commite puis utilise tasks --project . approve 1 avec le bon numéro. L'approbation seule
n'applique rien. Sauvegarde les preuves avant de nettoyer .godot ou les clones volumineux.

## Créer et accepter un asset

```powershell
& $q asset --project . blender --input C:/Art/heros.obj --license "Création interne"
& $q asset --project . comfy --input C:/QS/workflow-api.json --node 8 --license "Création interne"
& $q asset --project . runner --input C:/Art/heros.png --config C:/QS/trellis.json --license "Licence vérifiée du projet"
& $q asset --project . adopt ID_RETOURNE --dest assets/heros.glb
```

Ces exemples sont indépendants. Renseigne les droits réels de chaque source et modèle.
Blender prend OBJ, FBX, glTF et GLB. ComfyUI doit tourner sur 127.0.0.1, port 8188
par défaut. Exporte le workflow au format API avec un nœud SaveImage, indique son numéro.
Seule la première image PNG est récupérée. Les nœuds du workflow peuvent contacter des
services externes. Un délai dépassé ne supprime pas le job côté serveur.
Inspecte le fichier indiqué par preview avant adopt. Choisis .png pour ComfyUI, .glb
pour les autres. Le fichier et sa provenance sont créés sans écrasement. Les contrôles
d'intégrité ne garantissent ni les droits ni la qualité du maillage.

Exemple de C:/QS/trellis.json après avoir copié trellis_runner.py du kit dans C:/QS.

```json
{"model":"TRELLIS.2-4B 512 seed 42","argv":["C:/IA/trellis/python.exe","C:/QS/trellis_runner.py","{input}","{output}","--weights","C:/IA/poids/TRELLIS.2-4B","--seed","42"]}
```

L'adaptateur vise [TRELLIS.2](https://github.com/microsoft/TRELLIS.2) et requiert
l'environnement CUDA existant avec trellis2, o_voxel et les poids locaux complets.
Mode mémoire réduite, texture 1024, cible de 100 000 triangles. Les 12 Go de VRAM
ne sont pas garantis suffisants. Le kit ne distribue aucun poids. Pour Pixal3D
ou une autre variante, fournis ton propre exécutable qui reçoit une image et écrit un GLB.

## Mesurer une scène rendue

```powershell
& $q benchmark --project . --scene res://main.tscn --out C:/QS/ref --warmup 60 --frames 300
& $q benchmark --project . --scene res://main.tscn --out C:/QS/essai2 --baseline C:/QS/ref/frame.png --max-diff 0.01 --min-fps 60
```

Utilise deux dossiers neufs et une scène déterministe avec caméra, déjà importée.
La sonde lance le jeu avec une fenêtre et demande la désactivation de la synchronisation
verticale. Vérifie le GPU et le moteur dans report.json. Les temps entre images
incluent le travail CPU. Les pics mémoire sont ceux des compteurs Godot, pas la
RAM totale du processus ni la VRAM totale de Windows. Une valeur indisponible
est notée null. Les percentiles sont en ms. La différence moyenne RVB normalisée
compare la dernière image à la référence. Codes de sortie 0 conforme, 1 seuil dépassé,
2 mesure invalide. Les images uniformes sont rejetées. Voir godot.log pour les erreurs.

### Répéter une mesure

Depuis les sources, avec les dépendances installées, mesure la scène 3D fournie dans
un projet temporaire (960 × 540). Le dossier de sortie doit être neuf. Indique le chemin
réel de ton exécutable Godot.

```powershell
.\.venv\Scripts\python.exe tools/probe_render_stability.py --godot C:/Godot/Godot.exe --out C:/QS/mesure-01 --renderer forward_plus
```

Dans ton propre projet, tu peux aussi fixer les seuils de ton choix.

```powershell
& $q benchmark --project . --scene res://main.tscn --out C:/QS/serie-01 --repeat 3 --max-p95-ms 25 --max-spread-pct 15 --max-diff 0.01
```

Avec 2 à 10 lancements, chaque sous-dossier `run-01`, `run-02`… contient ses mesures,
son image et son journal. Par défaut, la première capture sert de référence aux suivantes.
Avec `--baseline`, toutes les captures sont comparées à la référence externe. Le rapport
global indique la médiane des FPS, le pire p95 et l’écart en pourcentage
(100 × (maximum − minimum) / médiane des FPS). Les seuils de p95 et d’écart sont
facultatifs. Le p95 limite la durée sous laquelle tombent 95 % des images de chaque essai.
Un changement de carte, de moteur de rendu, de version de Godot ou de résolution entre
deux essais invalide la série. Vérifie le champ `adapter` avant d’interpréter les mesures.

## Cibler les tests et déboguer

Dans C:/QS/tests.json, associe chaque chemin Git à tous ses tests concernés.
Exemple de contenu `{"player.gd":["res://tests/test_player.gd"]}`.

```powershell
& $q incremental --project . --map C:/QS/tests.json --base HEAD --plan
& $q incremental --project . --map C:/QS/tests.json --base HEAD --framework gut
& $q debug-snapshot player.gd 42 --replace-breakpoints --steps stepIn next stepOut
```

HEAD couvre les modifications locales et les nouveaux fichiers non ignorés.
Choisis main pour inclure aussi les commits de ta branche. Sans correspondance complète,
en cas de suppression ou sans changement, la suite entière est demandée. Utilise gdunit4
pour gdUnit4. Une carte incomplète peut omettre des dépendances indirectes. Garde la suite
complète avant fusion. Le débogage vise Godot DAP sur localhost:6006. Il remplace puis
efface les points d'arrêt du fichier, sans restauration. Maximum 20 pas. Les commandes
acceptées dépendent de l'adaptateur. Vérifie l'éditeur après un arrêt inattendu.


Pour une séquence MCP, remplace `step_over` par `"steps":["next","stepIn","stepOut"]`.
Maximum cinq actions par appel. Godot 4.8 a laissé la commande native de sortie sans réponse
pendant les essais. L’outil utilise donc au plus 20 pas de type `next` pour retrouver une
pile moins profonde. Une nouvelle interruption indépendante reste à examiner dans l’éditeur.

Pour vérifier la sélection incrémentale depuis les sources, exécute les deux commandes
avec le chemin de Godot. Elles téléchargent chacune une version précise de l’extension
depuis GitHub et utilisent un dépôt Git temporaire. Le premier lancement vérifie le
test ciblé. Le second ajoute un fichier sans correspondance et vérifie que la suite
complète détecte une erreur volontaire.

```powershell
.\.venv\Scripts\python.exe tests/probe_incremental.py --godot C:/Godot/Godot.exe --framework gut
.\.venv\Scripts\python.exe tests/probe_incremental.py --godot C:/Godot/Godot.exe --framework gdunit4
```
