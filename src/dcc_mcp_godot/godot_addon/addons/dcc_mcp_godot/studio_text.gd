@tool
extends RefCounted
# Words shown by Director Studio: English, and French when the editor is in
# French. Replies sent to the AI stay in English.

# What each tool does, as [English, French]. Reading tools share one sentence.
const ACTIONS := {
	"project.write_script": ["Write a script", "Écrit un script"],
	"scene.create_node": ["Add a node", "Ajoute un nœud"],
	"scene.set_property": ["Change a property", "Modifie une propriété"],
	"scene.save": ["Save the scene", "Enregistre la scène"],
	"roguelike.create_prototype": ["Install the roguelike prototype", "Installe le prototype roguelike"],
	"assets.set_plugin_enabled": ["Turn a plugin on or off", "Active ou coupe un plugin"],
	"create_animation": ["Create an animation", "Crée une animation"],
	"add_animation_track": ["Add an animation track", "Ajoute une piste d'animation"],
	"set_animation_keyframe": ["Set an animation key", "Pose une clé d'animation"],
	"remove_animation": ["Delete an animation", "Supprime une animation"],
	"apply_animation_preset": ["Apply an animation preset", "Applique une animation type"],
	"transition_animation_state": ["Change the animation state", "Change l'état d'animation"],
	"create_animation_tree": ["Create an animation tree", "Crée un arbre d'animation"],
	"set_tree_parameter": ["Change an animation tree parameter", "Modifie un paramètre d'arbre d'animation"],
	"add_state_machine_state": ["Add an animation state", "Ajoute un état d'animation"],
	"remove_state_machine_state": ["Remove an animation state", "Retire un état d'animation"],
	"add_state_machine_transition": ["Add an animation transition", "Ajoute une transition d'animation"],
	"remove_state_machine_transition": ["Remove an animation transition", "Retire une transition d'animation"],
	"set_blend_tree_node": ["Change an animation blend", "Modifie un mélange d'animations"],
	"add_audio_player": ["Add an audio player", "Ajoute un lecteur audio"],
	"add_audio_bus": ["Add an audio bus", "Ajoute un bus audio"],
	"add_audio_bus_effect": ["Add an audio effect", "Ajoute un effet audio"],
	"set_audio_bus": ["Change an audio bus", "Modifie un bus audio"],
	"batch_set_property": ["Change several nodes", "Modifie plusieurs nœuds"],
	"batch_execute": ["Do several steps at once", "Enchaîne plusieurs étapes"],
	"cross_scene_set_property": ["Change nodes in every scene", "Modifie des nœuds dans toutes les scènes"],
	"camera_2d_configure": ["Configure a 2D camera", "Règle une caméra 2D"],
	"csg_create": ["Create a CSG shape", "Crée une forme CSG"],
	"csg_set_operation": ["Change a CSG operation", "Modifie une opération CSG"],
	"csg_bake": ["Bake a CSG shape", "Convertit une forme CSG en maillage"],
	"create_csharp_script": ["Create a C# script", "Crée un script C#"],
	"attach_csharp_script": ["Attach a C# script", "Attache un script C#"],
	"edit_csharp_script": ["Edit a C# script", "Modifie un script C#"],
	"reload_plugin": ["Reload this plugin", "Recharge ce plugin"],
	"reload_project": ["Reload the open scene", "Recharge la scène ouverte"],
	"execute_editor_script": ["Run code in the editor", "Exécute du code dans l'éditeur"],
	"export_project": ["Export the game", "Exporte le jeu"],
	"write_project_file": ["Write a file", "Écrit un fichier"],
	"move_project_file": ["Move a file", "Déplace un fichier"],
	"rename_project_file": ["Rename a file", "Renomme un fichier"],
	"reimport_project_file": ["Reimport a file", "Réimporte un fichier"],
	"gridmap_set_item": ["Place a 3D grid cell", "Place une case de grille 3D"],
	"gridmap_fill": ["Fill a 3D grid", "Remplit une grille 3D"],
	"gridmap_clear": ["Empty a 3D grid", "Vide une grille 3D"],
	"set_input_action": ["Change an input action", "Modifie une action d'entrée"],
	"setup_navigation_region": ["Set up a navigation region", "Prépare une zone de navigation"],
	"setup_navigation_agent": ["Set up a navigation agent", "Prépare un agent de navigation"],
	"bake_navigation_mesh": ["Bake the navigation mesh", "Calcule le maillage de navigation"],
	"set_navigation_layers": ["Change navigation layers", "Modifie des couches de navigation"],
	"add_node": ["Add a node", "Ajoute un nœud"],
	"delete_node": ["Delete a node", "Supprime un nœud"],
	"duplicate_node": ["Duplicate a node", "Duplique un nœud"],
	"move_node": ["Move a node in the tree", "Déplace un nœud dans l'arbre"],
	"update_property": ["Change a property", "Modifie une propriété"],
	"add_resource": ["Assign a new resource", "Affecte une nouvelle ressource"],
	"assign_ui_texture": ["Assign a texture", "Affecte une texture"],
	"set_anchor_preset": ["Change interface anchors", "Modifie des ancres d'interface"],
	"rename_node": ["Rename a node", "Renomme un nœud"],
	"connect_signal": ["Connect a signal", "Connecte un signal"],
	"disconnect_signal": ["Disconnect a signal", "Déconnecte un signal"],
	"set_node_groups": ["Change node groups", "Modifie des groupes"],
	"create_particles": ["Create particles", "Crée des particules"],
	"set_particle_material": ["Change particles", "Modifie des particules"],
	"set_particle_color_gradient": ["Change particle colors", "Modifie les couleurs de particules"],
	"apply_particle_preset": ["Apply a particle preset", "Applique des particules types"],
	"setup_physics_body": ["Set up a physics body", "Règle un corps physique"],
	"setup_collision": ["Add a collision shape", "Ajoute une forme de collision"],
	"set_physics_layers": ["Change collision layers", "Modifie des couches de collision"],
	"add_raycast": ["Add a raycast", "Ajoute un rayon de détection"],
	"set_project_setting": ["Change a project setting", "Modifie un réglage du projet"],
	"create_resource": ["Create a resource", "Crée une ressource"],
	"edit_resource": ["Edit a resource", "Modifie une ressource"],
	"add_autoload": ["Add an autoload", "Ajoute un autoload"],
	"remove_autoload": ["Remove an autoload", "Retire un autoload"],
	"add_mesh_instance": ["Add a 3D mesh", "Ajoute un maillage 3D"],
	"setup_camera_3d": ["Set up a 3D camera", "Règle une caméra 3D"],
	"setup_lighting": ["Set up lighting", "Règle l'éclairage"],
	"setup_environment": ["Set up the environment", "Règle l'environnement"],
	"add_gridmap": ["Add a 3D grid", "Ajoute une grille 3D"],
	"set_material_3d": ["Change a 3D material", "Modifie un matériau 3D"],
	"create_scene": ["Create a scene", "Crée une scène"],
	"delete_scene": ["Delete a scene", "Supprime une scène"],
	"add_scene_instance": ["Add a scene instance", "Ajoute une instance de scène"],
	"save_scene": ["Save the scene", "Enregistre la scène"],
	"create_script": ["Create a script", "Crée un script"],
	"edit_script": ["Edit a script", "Modifie un script"],
	"attach_script": ["Attach a script", "Attache un script"],
	"create_fire_vfx": ["Create a fire effect", "Crée un effet de feu"],
	"create_shader": ["Create a shader", "Crée un shader"],
	"edit_shader": ["Edit a shader", "Modifie un shader"],
	"assign_shader_material": ["Assign a shader", "Affecte un shader"],
	"set_shader_param": ["Change a shader parameter", "Modifie un paramètre de shader"],
	"test_run": ["Run the project's tests", "Lance les tests du projet"],
	"create_theme": ["Create a theme", "Crée un thème"],
	"set_theme_color": ["Change a theme color", "Modifie une couleur du thème"],
	"set_theme_constant": ["Change a theme constant", "Modifie une constante du thème"],
	"set_theme_font_size": ["Change a theme font size", "Modifie une taille de police du thème"],
	"set_theme_stylebox": ["Change a theme style", "Modifie un style du thème"],
	"tilemap_set_cell": ["Place a tile", "Place une tuile"],
	"tilemap_fill_rect": ["Fill an area with tiles", "Remplit une zone de tuiles"],
	"tilemap_clear": ["Erase every tile", "Efface toutes les tuiles"],
	"install_combat_vfx_library": ["Install the combat effects", "Installe les effets de combat"],
	"create_combat_vfx": ["Create a combat effect", "Crée un effet de combat"],
	"create_dynamic_fire_vfx": ["Create a dynamic fire", "Crée un feu dynamique"],
	"create_spell_projectile": ["Create a spell projectile", "Crée un projectile magique"],
	"create_spellcasting_demo": ["Create the spell demo", "Crée la démo de sorts"],
	"visual_shader_create": ["Create a visual shader", "Crée un shader visuel"],
	"visual_shader_add_node": ["Add a visual shader node", "Ajoute un nœud de shader visuel"],
	"visual_shader_connect": ["Connect visual shader nodes", "Relie des nœuds de shader visuel"],
	"play_scene": ["Start the game", "Lance le jeu"],
	"stop_scene": ["Stop the game", "Arrête le jeu"],
	"lab_play": ["Play hidden games", "Joue des parties cachées"],
	"lab_find_cause": ["Find what broke the game", "Cherche ce qui a cassé le jeu"],
	"lab_compare": ["Compare two versions of the game", "Compare deux versions du jeu"],
	"lab_try_variants": ["Try variants of the game", "Essaie des variantes du jeu"],
	"lab_cancel": ["Stop the hidden games", "Arrête les parties cachées"],
	"simulate_key": ["Press a key", "Appuie sur une touche"],
	"simulate_mouse_click": ["Click in the game", "Clique dans le jeu"],
	"simulate_mouse_move": ["Move the mouse", "Bouge la souris"],
	"simulate_action": ["Trigger an input action", "Déclenche une action d'entrée"],
	"simulate_sequence": ["Play a sequence of inputs", "Joue une suite de commandes"],
	"set_game_node_property": ["Change the running game", "Modifie le jeu en cours"],
	"capture_frames": ["Capture images of the game", "Capture des images du jeu"],
	"cancel_capture_frames": ["Cancel the capture", "Annule la capture"],
	"start_recording": ["Record inputs", "Enregistre les commandes"],
	"stop_recording": ["Stop the recording", "Arrête l'enregistrement"],
	"replay_recording": ["Replay a recording", "Rejoue un enregistrement"],
	"click_button_by_text": ["Click a button", "Clique sur un bouton"],
	"navigate_to": ["Send a character somewhere", "Envoie un personnage quelque part"],
	"move_to": ["Move an object in the game", "Déplace un objet dans le jeu"],
	"execute_game_script": ["Call a function of the game", "Appelle une fonction du jeu"],
	"run_test_scenario": ["Play a test scenario", "Joue un scénario de test"],
	"run_stress_test": ["Measure performance", "Mesure les performances"],
	"commit_typed_action": ["Act in the game", "Agit dans le jeu"],
}
const READING := ["Look at the project", "Consulte le projet"]
const UNKNOWN := ["Unknown request", "Demande inconnue"]

const TEXT := {
	"title": ["Director Studio", "Director Studio"],
	"menu_open": ["Open Director Studio", "Ouvrir Director Studio"],
	"menu_stop": ["Stop the AI", "Arrêter l'IA"],
	"menu_resume": ["Let the AI work again", "Laisser l'IA reprendre"],
	"state_offline": ["No AI connected", "Aucune IA connectée"],
	"state_ready": ["The AI can work", "L'IA peut travailler"],
	"state_waiting": ["The AI is waiting for you", "L'IA attend ta réponse"],
	"state_stopped": ["The AI is stopped", "L'IA est arrêtée"],
	"stop": ["Stop the AI", "Arrêter l'IA"],
	"stop_hint": ["Refuses everything the AI asks until you let it resume.", "Refuse toutes les demandes de l'IA jusqu'à ce que tu la laisses reprendre."],
	"resume": ["Resume", "Reprendre"],
	"mode": ["Ask me", "Me demander"],
	"mode_free": ["Never", "Jamais"],
	"mode_careful": ["Before risky actions", "Avant une action risquée"],
	"mode_strict": ["Before every change", "Avant chaque modification"],
	"mode_hint": [
		"Risky: deleting, moving files, project settings, changes across scenes, running code in the editor.",
		"Risqué : supprimer, déplacer des fichiers, réglages du projet, changements dans plusieurs scènes, code exécuté dans l'éditeur.",
	],
	"mode_forced": ["Set by DCC_MCP_GODOT_STUDIO_MODE when the editor started.", "Fixé par DCC_MCP_GODOT_STUDIO_MODE au lancement de l'éditeur."],
	"hide_reads": ["Hide reads", "Masquer les lectures"],
	"feed_empty": ["What the AI does will appear here.", "Ce que fait l'IA s'affichera ici."],
	"column_time": ["Time", "Heure"],
	"column_action": ["Action", "Action"],
	"column_target": ["Target", "Cible"],
	"column_change": ["Before → after", "Avant → après"],
	"column_result": ["Result", "Résultat"],
	"result_waiting": ["Waiting for you", "Attend ta réponse"],
	"result_checkpoint": ["Saving a checkpoint", "Point de retour en cours"],
	"result_running": ["In progress", "En cours"],
	"result_ok": ["Done", "Fait"],
	"result_error": ["Failed", "Échec"],
	"result_refused": ["Refused", "Refusé"],
	"result_expired": ["No answer in time", "Pas de réponse à temps"],
	"result_lost": ["Connection lost", "Connexion perdue"],
	"allow": ["Allow", "Autoriser"],
	"allow_next": ["Allow the next try", "Autoriser le prochain essai"],
	"allow_always": ["Always allow this tool", "Toujours autoriser cet outil"],
	"allow_always_hint": ["Until the editor closes.", "Jusqu'à la fermeture de l'éditeur."],
	"refuse": ["Refuse", "Refuser"],
	"dismiss": ["Dismiss", "Ignorer"],
	"details": ["Details", "Détails"],
	"seconds_left": ["%d s left to answer", "Encore %d s pour répondre"],
	"too_late": ["The AI stopped waiting. Nothing was changed.", "L'IA n'attend plus. Rien n'a été modifié."],
	"reason_delete": ["This deletes something.", "Cette action supprime quelque chose."],
	"reason_setup": ["This changes how the project is set up.", "Cette action change la configuration du projet."],
	"reason_unsaved": ["Unsaved changes in the open scene would be lost.", "Les modifications non enregistrées de la scène ouverte seraient perdues."],
	"reason_references": ["Other files may still point to the old path.", "D'autres fichiers peuvent encore pointer vers l'ancien chemin."],
	"reason_many": ["This changes many files at once.", "Cette action change beaucoup de fichiers d'un coup."],
	"reason_outside": ["This writes outside the project. A checkpoint cannot undo it.", "Cette action écrit hors du projet. Un point de retour ne peut pas l'annuler."],
	"reason_code": ["This code can do anything you can do, outside the project too. Read it first.", "Ce code peut faire tout ce que tu peux faire, même hors du projet. Lis-le d'abord."],
	"reason_write": ["You asked to approve every change.", "Tu as demandé à valider chaque modification."],
	"reason_unknown": ["Director Studio does not know this request.", "Director Studio ne connaît pas cette demande."],
	"checkpoints": ["Checkpoints", "Points de retour"],
	"checkpoint_auto": ["Before the AI's changes", "Avant les changements de l'IA"],
	"checkpoint_auto_hint": ["Saves a checkpoint by itself before the AI changes the project.", "Enregistre un point de retour tout seul avant que l'IA modifie le projet."],
	"checkpoint_create": ["Save one now", "En créer un"],
	"checkpoint_restore": ["Go back here…", "Revenir ici…"],
	"checkpoint_empty": ["No checkpoint yet.", "Aucun point de retour pour l'instant."],
	"checkpoint_manual": ["Saved by you", "Créé par toi"],
	"checkpoint_lab": ["For the Labo", "Pour le Labo"],
	"lab": ["Labo", "Labo"],
	"lab_current": ["current", "actuel"],
	"lab_button_play": ["Look for crashes", "Chercher les plantages"],
	"lab_button_find_cause": ["What broke it?", "Qui a cassé ?"],
	"lab_button_compare": ["Domino effect", "Effet domino"],
	"lab_hint_play": ["Plays 4 games of 20 s by itself, out of sight, in a few seconds. Your saves are not touched.", "Joue 4 parties de 20 s tout seul, sans rien afficher, en quelques secondes. Tes sauvegardes ne sont pas touchées."],
	"lab_hint_find_cause": ["Plays older checkpoints to find the exact change that broke the game.", "Rejoue les anciens points de retour pour trouver le changement exact qui a cassé le jeu."],
	"lab_hint_compare": ["Plays the same game on two versions and lists what differs, in order. Uses the selected checkpoint, or the last but one.", "Joue la même partie sur deux versions et liste ce qui diffère, dans l'ordre. Utilise le point de retour choisi, sinon l'avant-dernier."],
	"lab_no_scene": ["The project has no main scene yet.", "Le projet n'a pas encore de scène principale."],
	"lab_no_point": ["Needs at least one checkpoint.", "Il faut au moins un point de retour."],
	"lab_guard": ["Guard: replay after each change", "Gardien : rejouer à chaque changement"],
	"lab_guard_hint": ["Replays the game out of sight after the AI's changes. When it breaks, finds which change did it.", "Rejoue le jeu sans l'afficher après les changements de l'IA. S'il casse, cherche quel changement en est la cause."],
	"lab_go_back": ["Go back to the last version that works…", "Revenir à la dernière version qui marche…"],
	"lab_empty": ["The Labo plays your game out of sight, much faster than you could. Nothing it does changes the project.", "Le Labo joue à ton jeu sans l'afficher, bien plus vite que toi. Rien de ce qu'il fait ne modifie le projet."],
	"lab_by_guard": ["Started by the guard", "Lancé par le gardien"],
	"lab_step_play": ["Playing…", "Parties en cours…"],
	"lab_step_guard": ["Playing…", "Parties en cours…"],
	"lab_step_find_cause": ["Looking for a game that fails…", "Cherche une partie qui échoue…"],
	"lab_step_shrink": ["Removing the useless inputs…", "Retire les commandes inutiles…"],
	"lab_step_search": ["Playing the older versions…", "Joue les anciennes versions…"],
	"lab_step_narrow": ["Looking for the exact lines…", "Cherche les lignes exactes…"],
	"lab_step_confirm": ["Checking the culprit…", "Vérifie le coupable…"],
	"lab_step_compare": ["Playing both versions…", "Joue les deux versions…"],
	"lab_step_variants": ["Playing the variants…", "Joue les variantes…"],
	"lab_games": ["Hidden games: %d", "Parties cachées : %d"],
	"lab_cost": ["Hidden games: %d, in %.1f s", "Parties cachées : %d, en %.1f s"],
	"lab_moved": ["The project changed meanwhile: play again to be sure.", "Le projet a changé pendant ce temps : relance pour être sûr."],
	"lab_cancelled": ["Stopped.", "Arrêté."],
	"lab_problem": ["The Labo could not play: %s", "Le Labo n'a pas pu jouer : %s"],
	"lab_passed": ["No failure. Games: %d, or %d s of play.", "Aucun échec. Parties : %d, soit %d s de jeu."],
	"lab_failed": ["Games that fail: %d of %d", "Parties en échec : %d sur %d"],
	"lab_rule": ["Broken rule: %s. Found: %s", "Règle non respectée : %s. Trouvé : %s"],
	"lab_quit": ["The game closed itself.", "Le jeu s'est fermé tout seul."],
	"lab_crash": ["The game crashed.", "Le jeu a planté."],
	"lab_frozen": ["The game stopped responding.", "Le jeu ne répond plus."],
	"lab_after": ["After %.2f s of play", "Après %.2f s de jeu"],
	"lab_no_input": ["It happens without touching anything.", "Cela arrive sans toucher à rien."],
	"lab_inputs": ["To see it yourself, from the start of the scene:", "Pour le voir toi-même, depuis le début de la scène :"],
	"lab_mouse": ["Mouse", "Souris"],
	"lab_release": ["release %s", "relâcher %s"],
	"lab_found": ["This change broke the game:", "Voici ce qui a cassé le jeu :"],
	"lab_file_added": ["file added", "fichier ajouté"],
	"lab_file_removed": ["file removed", "fichier supprimé"],
	"lab_file_changed": ["file changed", "fichier modifié"],
	"lab_confirmed": ["Checked: without it, today's project no longer fails.", "Vérifié : sans lui, le projet d'aujourd'hui n'échoue plus."],
	"lab_unconfirmed": ["Not confirmed on today's project: something else may be involved.", "Non confirmé sur le projet d'aujourd'hui : autre chose joue peut-être aussi."],
	"lab_innocent": ["Other changes cleared: %d", "Autres changements innocentés : %d"],
	"lab_between": ["Between \"%s\" and \"%s\"", "Entre « %s » et « %s »"],
	"lab_not_failing": ["The game holds: nothing to look for.", "Le jeu tient : rien à chercher."],
	"lab_always_failing": ["It already failed in the oldest checkpoint.", "Il échouait déjà au plus ancien point de retour."],
	"lab_unknown_origin": ["No older checkpoint can be played without this failure.", "Aucun ancien point de retour ne peut être joué sans cet échec."],
	"lab_unstable": ["The same inputs do not always fail: something is random or follows the real clock.", "Les mêmes commandes n'échouent pas toujours : quelque chose est aléatoire ou suit l'horloge réelle."],
	"lab_same": ["No difference with \"%s\".", "Aucune différence avec « %s »."],
	"lab_different": ["Compared with \"%s\"", "Par rapport à « %s »"],
	"lab_at_start": ["The change itself", "Le changement lui-même"],
	"lab_later": ["What it leads to", "Ce qu'il entraîne"],
	"lab_errors_before": ["Errors before", "Erreurs avant"],
	"lab_errors_after": ["Errors now", "Erreurs maintenant"],
	"lab_best": ["Best: %s", "Meilleure : %s"],
	"checkpoint_first": ["When the AI arrived", "À l'arrivée de l'IA"],
	"checkpoint_before": ["Before: %s", "Avant : %s"],
	"checkpoint_before_restore": ["Before going back", "Avant le retour"],
	"checkpoint_busy": ["Looking at the project files…", "Lecture des fichiers du projet…"],
	"checkpoint_same": ["Nothing changed since the last checkpoint.", "Rien n'a changé depuis le dernier point."],
	"checkpoint_saved": ["Checkpoint saved.", "Point de retour enregistré."],
	"checkpoint_failed": ["The checkpoint could not be saved: %s", "Le point de retour n'a pas pu être enregistré : %s"],
	"checkpoint_files": ["%d files", "%d fichiers"],
	"checkpoint_uncovered": ["%d files too large to keep", "%d fichiers trop gros pour être gardés"],
	"restore_title": ["Go back to %s?", "Revenir à %s ?"],
	"restore_intro": ["The project files return to that moment, your own changes included. The present state is saved first, so you can come back.", "Les fichiers du projet reviennent à ce moment-là, tes propres modifications comprises. L'état actuel est d'abord enregistré : tu pourras y revenir."],
	"restore_nothing": ["The project is already in this state.", "Le projet est déjà dans cet état."],
	"restore_rewrite": ["Restored: %d", "Remis en l'état : %d"],
	"restore_remove": ["Removed, because created since: %d", "Retirés, car créés depuis : %d"],
	"restore_uncovered": ["Cannot be restored: %d", "Impossibles à restaurer : %d"],
	"restore_more": ["… and %d more", "… et %d autres"],
	"restore_confirm": ["Go back", "Revenir"],
	"cancel": ["Cancel", "Annuler"],
	"restore_done": ["Back to %s. %d files restored, %d removed.", "Retour à %s. %d fichiers remis en l'état, %d retirés."],
	"restore_partial": ["%d files could not be restored: %s", "%d fichiers n'ont pas pu être restaurés : %s"],
	"restore_failed": ["Nothing was restored: %s", "Rien n'a été restauré : %s"],
	"restore_restart": ["Project settings changed. Restart the editor to apply all of them.", "Des réglages du projet ont changé. Redémarre l'éditeur pour tous les appliquer."],
	"detail_empty": ["Select a line to see what was sent and answered.", "Choisis une ligne pour voir la demande et la réponse."],
	"detail_request": ["Request", "Demande"],
	"detail_answer": ["Answer", "Réponse"],
	"detail_code": ["Code that would run", "Code qui serait exécuté"],
	"detail_cut": ["[… %d more characters]", "[… encore %d caractères]"],
	"lines": ["%d lines", "%d lignes"],
	"steps": ["%d steps", "%d étapes"],
	"lab_variants": ["%d variants", "%d variantes"],
}

static var _column := -1


# Tests set the language; otherwise the editor decides.
static func use_french(french: bool) -> void:
	_column = 1 if french else 0


static func column() -> int:
	if _column < 0:
		var language := ""
		if EditorInterface.has_method("get_editor_language"): language = str(EditorInterface.call("get_editor_language"))
		if language.is_empty(): language = str(EditorInterface.get_editor_settings().get_setting("interface/editor/editor_language"))
		_column = 1 if language.begins_with("fr") else 0
	return _column


static func get_text(key: String) -> String:
	return TEXT[key][column()]


static func action(name: String, is_read: bool) -> String:
	if name in ACTIONS: return ACTIONS[name][column()]
	return READING[column()] if is_read else UNKNOWN[column()]


# The object of a request, in the words of its parameters.
static func target(name: String, params: Dictionary) -> String:
	match name:
		"batch_execute":
			var commands = params.get("commands", [])
			var parts: Array[String] = []
			if commands is Array:
				for item in commands.slice(0, 3):
					if item is Dictionary: parts.append(_target_of(str(item.get("command", "")), item.get("params", {})))
			return "%s: %s" % [get_text("steps") % (commands.size() if commands is Array else 0), ", ".join(parts)]
		"lab_try_variants":
			return get_text("lab_variants") % params.variants.size() if params.get("variants") is Array else ""
		"simulate_sequence", "replay_recording":
			var events = params.get("events", [])
			return get_text("steps") % events.size() if events is Array and not events.is_empty() else ""
	return _target_of(name, params)


static func _target_of(_name: String, params) -> String:
	if not params is Dictionary: return ""
	if params.has("keycode"): return OS.get_keycode_string(int(params.keycode))
	var place := ""
	for key in ["node_path", "path", "scene", "from_path", "scene_path", "script_path", "source_path", "target_path", "player_path", "text", "action", "key", "plugin_name", "query", "suite"]:
		if params.has(key) and not str(params[key]).is_empty():
			place = str(params[key])
			break
	var parts: Array[String] = []
	if not place.is_empty(): parts.append(place)
	for key in ["name", "new_name", "to_path", "property", "method", "type"]:
		if params.has(key) and not str(params[key]).is_empty() and parts.size() < 3: parts.append(str(params[key]))
	return " · ".join(parts)
