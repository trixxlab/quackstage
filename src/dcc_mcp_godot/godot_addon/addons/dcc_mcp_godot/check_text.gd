@tool
extends RefCounted
# The sentences of the checks: what is wrong, then what to do, in English and
# in French. The AI always reads the English ones.
#
#   error    it cannot work, or it must not leave with the game
#   warning  it probably does not do what its author wanted
#   info     good to know

const LEVELS := ["error", "warning", "info"]
const FINDINGS := {
	# --- Code ---
	"script_error": ["error", "This script does not compile: %s", "Ce script ne compile pas : %s", "Fix the line.", "Corriger la ligne."],
	"missing_file": ["error", "This file does not exist: %s", "Ce fichier n'existe pas : %s", "Give the right path or remove the reference.", "Donner le bon chemin ou retirer la référence."],
	"wrong_case": ["error", "Works on Windows only: %s is really named %s", "Ne marche que sous Windows : %s s'appelle en fait %s", "Write the name exactly like the file: an exported game tells capitals apart.", "Écrire le nom exactement comme le fichier : un jeu exporté distingue les majuscules."],
	"missing_method": ["error", "No method %s to receive the signal %s", "Aucune méthode %s pour recevoir le signal %s", "Write the method or disconnect the signal.", "Écrire la méthode ou déconnecter le signal."],
	"missing_signal": ["error", "The signal %s does not exist on %s", "Le signal %s n'existe pas sur %s", "Connect an existing signal.", "Connecter un signal qui existe."],
	"missing_node": ["warning", "The node %s does not exist in %s", "Le nœud %s n'existe pas dans %s", "Fix the path, or check that the node is there with get_node_or_null().", "Corriger le chemin, ou vérifier la présence du nœud avec get_node_or_null()."],
	"unknown_action": ["error", "The input action \"%s\" does not exist%s", "L'action « %s » n'existe pas dans les commandes%s", "Add it to the Input Map or fix the name.", "L'ajouter aux commandes du projet ou corriger le nom."],
	"unknown_group": ["warning", "Nothing is ever in the group \"%s\"%s", "Rien n'est jamais dans le groupe « %s »%s", "Add nodes to the group or fix the name.", "Ajouter des nœuds au groupe ou corriger le nom."],
	"unknown_animation": ["warning", "No animation is named \"%s\"%s", "Aucune animation ne s'appelle « %s »%s", "Create it or fix the name.", "La créer ou corriger le nom."],
	"writes_in_project": ["error", "The game writes to %s: an exported game cannot", "Le jeu écrit dans %s : impossible une fois exporté", "Write to user:// instead.", "Écrire dans user:// à la place."],
	"lists_project": ["warning", "The game lists the folder %s: the names differ once exported", "Le jeu liste le dossier %s : les noms changent une fois exporté", "Use ResourceLoader.list_directory() instead of DirAccess.", "Utiliser ResourceLoader.list_directory() au lieu de DirAccess."],
	"copied_code": ["info", "The function %s is the same as in %s (%d lines)", "La fonction %s est identique à celle de %s (%d lignes)", "Keep it in one place only.", "La garder à un seul endroit."],
	# --- Release ---
	"no_main_scene": ["error", "The project has no main scene", "Le projet n'a pas de scène principale", "Choose it in the project settings.", "La choisir dans les paramètres du projet."],
	"no_name": ["warning", "The game has no name", "Le jeu n'a pas de nom", "Fill in application/config/name.", "Remplir application/config/name."],
	"no_version": ["info", "The game has no version number", "Le jeu n'a pas de numéro de version", "Fill in application/config/version.", "Remplir application/config/version."],
	"no_icon": ["warning", "The game has no icon", "Le jeu n'a pas d'icône", "Fill in application/config/icon.", "Remplir application/config/icon."],
	"no_preset": ["error", "Nothing says how to export the game", "Rien ne dit comment exporter le jeu", "Add an export preset in Project > Export.", "Ajouter un préréglage dans Projet > Exporter."],
	"no_template": ["error", "The export templates of this Godot are not installed", "Les modèles d'export de ce Godot ne sont pas installés", "Install them from Editor > Manage Export Templates.", "Les installer depuis Éditeur > Gérer les modèles d'exportation."],
	"no_export_path": ["info", "The preset \"%s\" has no destination yet", "Le préréglage « %s » n'a pas encore de destination", "Choose where to export.", "Choisir où exporter."],
	"not_exported": ["error", "This file is read by the game but missing from the export \"%s\"", "Ce fichier est lu par le jeu mais absent de l'export « %s »", "Add *.%s to the files to include in the preset.", "Ajouter *.%s aux fichiers à inclure dans le préréglage."],
	"example_package": ["warning", "The Android preset \"%s\" still has an example name: %s", "Le préréglage Android « %s » a encore un nom d'exemple : %s", "Give it a name of your own: it can never change afterwards.", "Lui donner un nom à toi : il ne pourra plus changer ensuite."],
	"permissions": ["warning", "The Android preset \"%s\" asks for sensitive rights: %s", "Le préréglage Android « %s » demande des droits sensibles : %s", "Keep only what the game really uses.", "Ne garder que ce que le jeu utilise vraiment."],
	"secret": ["error", "A secret key (%s) is written here: every player could read it", "Une clé secrète (%s) est écrite ici : tous les joueurs pourraient la lire", "Remove it, then cancel this key with its provider.", "La retirer, puis annuler cette clé chez son fournisseur."],
	"maybe_secret": ["warning", "This looks like a password or a key", "Cela ressemble à un mot de passe ou à une clé", "If it is one, remove it from the project.", "Si c'en est un, le retirer du projet."],
	"local_address": ["warning", "This address only exists on your computer: %s", "Cette adresse n'existe que sur ton ordinateur : %s", "Use the public address in the exported game.", "Utiliser l'adresse publique dans le jeu exporté."],
	"prints": ["info", "Messages written to the console: %d", "Messages écrits dans la console : %d", "Remove those that are only there to debug.", "Retirer ceux qui ne servent qu'à déboguer."],
	"work_file": ["warning", "A working file is in the project (%s)", "Un fichier de travail est dans le projet (%s)", "Move it out, or to a folder with a .gdignore file.", "Le sortir, ou le mettre dans un dossier avec un fichier .gdignore."],
	"work_folder": ["info", "This folder looks like a workshop: %d files", "Ce dossier ressemble à un atelier : %d fichiers", "Exclude it from the export presets.", "L'exclure des préréglages d'export."],
	"no_license": ["info", "No licence found for %d files of kind %s: %s", "Aucune licence trouvée pour %d fichiers de type %s : %s", "Write where they come from in a CREDITS file next to them.", "Noter leur origine dans un fichier CREDITS à côté."],
	"unused_files": ["info", "Files that nothing seems to use: %d (%s)", "Fichiers que rien ne semble utiliser : %d (%s)", "Check the list, then remove them.", "Vérifier la liste, puis les supprimer."],
	# --- Models ---
	"import_pending": ["warning", "This model is not imported yet", "Ce modèle n'est pas encore importé", "Come back to the editor: it imports new files when its window is in front.", "Revenir dans l'éditeur : il importe les nouveaux fichiers quand sa fenêtre est devant."],
	"not_imported": ["error", "This model cannot be opened", "Ce modèle ne s'ouvre pas", "Import it again, or export it again from its source.", "Le réimporter, ou l'exporter à nouveau depuis sa source."],
	"many_triangles": ["warning", "Too detailed for this game: %d triangles, for a budget of %d", "Trop détaillé pour ce jeu : %d triangles, pour un budget de %d", "Simplify it with repair_model.", "Le simplifier avec « Réparer »."],
	"big_texture": ["warning", "Textures too large: %d pixels, for a budget of %d", "Textures trop grandes : %d pixels, pour un budget de %d", "Reduce them with repair_model.", "Les réduire avec « Réparer »."],
	"many_materials": ["warning", "%d separate surfaces to draw, for a budget of %d", "%d surfaces à dessiner séparément, pour un budget de %d", "Join the materials that look alike.", "Réunir les matériaux qui se ressemblent."],
	"holes": ["warning", "Holes in the surface: %d", "Trous dans la surface : %d", "Fill them with repair_model.", "Les boucher avec « Réparer »."],
	"inside_out": ["warning", "Turned inside out: %d parts", "Retourné comme un gant : %d parties", "Turn the faces with repair_model.", "Retourner les faces avec « Réparer »."],
	"crumbs": ["warning", "Tiny loose pieces: %d", "Miettes détachées : %d", "Remove them with repair_model.", "Les retirer avec « Réparer »."],
	"no_uv": ["error", "It has a texture but no UVs: the texture cannot show", "Il a une texture mais pas d'UV : la texture ne peut pas s'afficher", "Unwrap it in Blender.", "Le déplier dans Blender."],
	"no_normals": ["warning", "It has no normals: the light will be wrong", "Il n'a pas de normales : la lumière sera fausse", "Compute them with repair_model.", "Les calculer avec « Réparer »."],
	"fake_alpha": ["warning", "Drawn as transparent although it is not: slow, and parts may show through", "Dessiné comme transparent alors qu'il est opaque : lent, et des parties peuvent se voir au travers", "Make it opaque with repair_model.", "Le rendre opaque avec « Réparer »."],
	"far_pivot": ["warning", "Its pivot is %s m away from the model", "Son pivot est à %s m du modèle", "Bring it under the model with repair_model.", "Le ramener sous le modèle avec « Réparer »."],
	"odd_size": ["warning", "Odd size: %s m", "Taille étrange : %s m", "Give its height to repair_model.", "Donner sa hauteur dans « Réparer »."],
	"uneven_scale": ["info", "Stretched by an uneven scale: its collisions will be wrong", "Étiré par une échelle inégale : ses collisions seront fausses", "Apply the scale with repair_model.", "Appliquer l'échelle avec « Réparer »."],
	"no_lod": ["info", "Always drawn in full detail, even far away (%d triangles)", "Toujours dessiné en détail, même de loin (%d triangles)", "Turn on Generate LODs in its import settings.", "Activer « Generate LODs » dans ses réglages d'import."],
	"odd_detail": ["info", "Does not match the other models: %s times apart in detail (%s)", "Détonne parmi les autres modèles : %s fois d'écart en finesse (%s)", "Bring its triangles closer to the others.", "Rapprocher ses triangles de ceux des autres."],
	"odd_texture": ["info", "Does not match the other models: %s times apart in texture sharpness (%s)", "Détonne parmi les autres modèles : %s fois d'écart en netteté de texture (%s)", "Bring its texture size closer to the others.", "Rapprocher la taille de sa texture de celle des autres."],
	# --- Animations ---
	"broken_track": ["warning", "The animation \"%s\" moves nothing on %d of %d tracks: %s", "L'animation « %s » ne bouge rien sur %d pistes sur %d : %s", "Fix the paths of the tracks.", "Corriger les chemins des pistes."],
	"empty_animation": ["info", "The animation \"%s\" is empty", "L'animation « %s » est vide", "Fill it or remove it.", "La remplir ou la supprimer."],
	"loop_jump": ["warning", "The animation \"%s\" jumps when it starts again: %s", "L'animation « %s » saute quand elle recommence : %s", "Make the last key the same as the first.", "Rendre la dernière clé identique à la première."],
	"no_loop": ["warning", "The animation \"%s\" is a cycle but does not loop", "L'animation « %s » est un cycle mais ne boucle pas", "Turn on its loop, in the import settings if it comes from a model.", "Activer sa boucle, dans les réglages d'import si elle vient d'un modèle."],
	"sliding_feet": ["warning", "The feet slide in the animation \"%s\", at about %s m/s", "Les pieds glissent dans l'animation « %s », d'environ %s m/s", "Clean the contacts in Blender, or use another animation.", "Nettoyer les appuis dans Blender, ou prendre une autre animation."],
	"walk_speed": ["info", "The animation \"%s\" is made for a character moving at %s m/s", "L'animation « %s » est faite pour un personnage qui avance à %s m/s", "Move at this speed, or change the playback speed.", "Avancer à cette vitesse, ou changer la vitesse de lecture."],
	"tree_animation": ["error", "The animation tree uses \"%s\", which does not exist", "L'arbre d'animation utilise « %s », qui n'existe pas", "Fix the name or create the animation.", "Corriger le nom ou créer l'animation."],
	# --- Interfaces ---
	"off_screen": ["warning", "%s leaves the screen", "%s sort de l'écran", "Anchor it to the nearest side, or put it in a container.", "L'ancrer au bord le plus proche, ou le mettre dans un conteneur."],
	"covered": ["error", "%s cannot be clicked: %s is in front of it", "Impossible de cliquer sur %s : %s est devant", "Move one of them, or set the mouse filter of the one in front to Ignore.", "Déplacer l'un des deux, ou régler le filtre souris de celui de devant sur « Ignorer »."],
	"small_target": ["warning", "%s is too small for a finger: %d points instead of 48", "%s est trop petit pour un doigt : %d points au lieu de 48", "Make it larger on phones.", "L'agrandir sur téléphone."],
	"text_cut": ["warning", "The text %s is cut", "Le texte %s est coupé", "Give it more room, or let it wrap.", "Lui donner plus de place, ou le laisser passer à la ligne."],
	"text_out": ["warning", "The text %s leaves its frame %s", "Le texte %s dépasse de son cadre %s", "Put it in a container, or let it wrap.", "Le mettre dans un conteneur, ou le laisser passer à la ligne."],
	"text_overlap": ["warning", "The text %s is written over %s", "Le texte %s s'écrit par-dessus %s", "Put them in the same container.", "Les mettre dans le même conteneur."],
	"small_text": ["warning", "The text %s is hard to read: %d pixels high", "Le texte %s est difficile à lire : %d pixels de haut", "Use a larger font size.", "Prendre une taille de police plus grande."],
	"low_contrast": ["warning", "The text %s barely stands out: contrast of %s, 4.5 is comfortable", "Le texte %s se détache mal : contraste de %s, 4.5 est confortable", "Make the text lighter or its background darker.", "Éclaircir le texte ou assombrir son fond."],
	"missing_letters": ["warning", "The font of %s lacks these letters: %s", "Il manque des lettres à la police de %s : %s", "Add a fallback font that has them.", "Ajouter une police de secours qui les contient."],
	"no_focus": ["warning", "None of the %d controls of this screen can be used with a gamepad or the keyboard", "Aucun des %d éléments de cet écran ne s'utilise à la manette ou au clavier", "Set their focus mode to All.", "Régler leur mode de focus sur « Tous »."],
	"no_first_focus": ["warning", "Nothing is selected when this screen opens: a gamepad cannot start", "Rien n'est sélectionné à l'ouverture de cet écran : une manette ne peut pas commencer", "Call grab_focus() on the first button.", "Appeler grab_focus() sur le premier bouton."],
	"focus_lost": ["warning", "%s cannot be reached with a gamepad or the keyboard", "%s est inaccessible à la manette ou au clavier", "Set its focus mode to All and its neighbours.", "Régler son mode de focus sur « Tous » et ses voisins."],
	"untranslated": ["info", "The text %s stays the same in every language", "Le texte %s reste le même dans toutes les langues", "Add it to the translations.", "L'ajouter aux traductions."],
	# --- Worlds ---
	"bad_start": ["error", "The player cannot leave the start (%s)", "Le joueur ne peut pas quitter le départ (%s)", "Move the start, or give it a floor with a collision.", "Déplacer le départ, ou lui donner un sol avec une collision."],
	"fall_out": ["warning", "The player can walk out of the world and fall forever: an opening %s wide", "Le joueur peut marcher hors du monde et tomber sans fin : ouverture de %s", "Close the opening, or bring the player back when it falls.", "Fermer l'ouverture, ou ramener le joueur quand il tombe."],
	"jump_out": ["warning", "The player can jump out of the world and fall forever: a place %s wide", "Le joueur peut sauter hors du monde et tomber sans fin : endroit large de %s", "Raise the wall, or bring the player back when it falls.", "Rehausser le mur, ou ramener le joueur quand il tombe."],
	"trap": ["warning", "The player can get in but never out: a place %s wide", "Le joueur peut y entrer mais jamais en sortir : endroit large de %s", "Add a way out, or close the way in.", "Ajouter une sortie, ou fermer l'entrée."],
	"unreachable": ["warning", "The player can never reach %s", "Le joueur ne peut jamais atteindre %s", "Open a way, or bring it closer. A door that opens must be given in `ignore`.", "Ouvrir un passage ou le rapprocher. Si une porte s'ouvre, l'indiquer dans les réglages."],
	"walk_through": ["warning", "The player walks through %s as if it were not there (%d alike)", "Le joueur traverse %s comme s'il n'existait pas (%d pareils)", "Give it a collision shape.", "Lui donner une forme de collision."],
	"floating": ["warning", "%s hangs %s above the ground, unlike the %d others", "%s flotte à %s du sol, contrairement aux %d autres", "Put it down on the ground.", "Le poser sur le sol."],
	"buried": ["warning", "%s is sunk %s into the ground, unlike the %d others", "%s est enfoncé de %s dans le sol, contrairement aux %d autres", "Raise it to the ground.", "Le remonter au niveau du sol."],
	"off_navmesh": ["warning", "%s stands outside the navigation mesh, %s away: it cannot find its way", "%s se trouve hors du maillage de navigation, à %s : il ne trouvera pas son chemin", "Move it, or bake the navigation again.", "Le déplacer, ou recalculer la navigation."],
	"no_navmesh": ["error", "%s looks for its way, but the scene has no navigation mesh", "%s cherche son chemin, mais la scène n'a aucun maillage de navigation", "Add a NavigationRegion and bake it.", "Ajouter une NavigationRegion et la calculer."],
	"does_not_run": ["error", "The game breaks while it is played: %s", "Le jeu casse pendant qu'on y joue : %s", "Look for the cause with lab_find_cause.", "Chercher la cause avec « Qui a cassé ? »."],
}


static func level_of(finding: Dictionary) -> String:
	return finding.get("severity", FINDINGS[finding.id][0])


static func problem(finding: Dictionary, french := false) -> String:
	return _fill(FINDINGS[finding.id][2 if french else 1], _values(finding, french))


static func advice(finding: Dictionary, french := false) -> String:
	var text: String = FINDINGS[finding.id][4 if french else 3]
	return text % finding.advice if finding.has("advice") else text


# Names that come from the project may themselves hold a percent sign.
static func _fill(text: String, values: Array) -> String:
	return text % values.slice(0, text.count("%s") + text.count("%d")) if "%" in text else text


static func _values(finding: Dictionary, french: bool) -> Array:
	var values: Array = finding.values.duplicate()
	if finding.id in ["unknown_action", "unknown_group", "unknown_animation"]:
		values[1] = "" if str(values[1]).is_empty() else (" (« %s » ?)" if french else " (\"%s\"?)") % values[1]
	return values
