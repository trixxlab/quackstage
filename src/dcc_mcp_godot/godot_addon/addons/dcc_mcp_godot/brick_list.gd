extends RefCounted
# What each brick is: files copied into a project that then work without the addon.
# Texts are [English, French], as everywhere in Director Studio.
#   autoload  the name under which scripts call it, its script is <brick>.gd
#   sounds    made when the brick is added, into its folder sounds/
#   needs     bricks added with it; better: bricks that make it better
#   how       what to write next, for a person or an AI

const BRICKS := {
	"music": {
		"title": ["Living music", "Musique vivante"],
		"about": ["Music in layers that grows with the danger, changes on the beat and plays a short phrase when one wins or loses.", "Une musique en couches qui monte avec le danger, change en rythme et joue une petite phrase quand on gagne ou perd."],
		"autoload": "Music",
		"how": ["Music.play(\"res://music/<name>/<name>.tres\")  # made by compose_music", "Music.intensity = 0.9  # 0 calm, 1 danger", "Music.stinger(\"win\")  # or lose, surprise", "Set danger_group to a group of enemies and the music follows them without code"],
	},
	"feel": {
		"title": ["Sensations", "Sensations"],
		"about": ["Hits that are felt: a short stop, a shake, a squash, sparks, words such as POW!, sounds that climb. Buttons, jumps and landings need no code.", "Des coups qui se sentent : bref arrêt, secousse, écrasement, étincelles, des mots comme PAF !, des sons qui montent. Boutons, sauts et atterrissages sans code."],
		"autoload": "Feel",
		"sounds": ["hit", "punch", "hurt", "uh_oh", "jump", "double_jump", "boing", "land", "squeak", "step", "dash", "coin", "gem", "heal", "power_up", "shoot", "slash", "explosion", "win", "ta_da", "lose", "sad_trombone", "splat", "fart", "click", "hover", "error", "honk"],
		"how": ["Feel.play(\"hit\", enemy)  # hit hurt jump land dash coin gem heal power_up shoot slash explosion death win lose boing splat fart click", "Feel.look = \"cartoon\"  # punchy, cartoon, soft, retro", "Feel.strength = 0  # for players who need less"],
	},
	"movement": {
		"title": ["Characters that feel good", "Personnages agréables"],
		"about": ["A 2D and a 3D character with jumps set by height and time, forgiveness at the edges, walls, dashes, steps and a camera that follows.", "Un personnage 2D et un 3D : sauts réglés en hauteur et en durée, indulgence aux bords, murs, ruées, marches et caméra qui suit."],
		"inputs": true,
		"better": ["feel"],
		"how": ["Add res://bricks/movement/mover_2d.tscn or mover_3d.tscn to a scene that has a floor", "Set preset to tight, floaty, heavy or slippery, or jump_height and jump_time yourself", "jumps = 2, wall_jump = true, dash_length = 260 (2D pixels) or 6 (3D metres)"],
	},
	"party": {
		"title": ["Party", "Bazar"],
		"about": ["Twenty-two ways to change any game for a laugh: big heads, googly eyes, a rain of ducks, a silent movie, a wildlife documentary. Drawn at random, or voted by players and Twitch viewers.", "Vingt-deux façons de détourner n'importe quel jeu : grosses têtes, yeux qui roulent, pluie de canards, film muet, documentaire animalier. Au hasard, ou au vote des joueurs et d'un chat Twitch."],
		"autoload": "Party",
		"better": ["feel", "music", "voices"],
		"how": ["F9 draws a surprise while playing", "Party.start(\"googly_eyes\")  # until Party.stop(\"googly_eyes\")", "Party.vote()  # three choices, keys 1 to 3", "Set every = 45 for a surprise every 45 seconds"],
	},
	"clips": {
		"title": ["Clips to share", "Clips à partager"],
		"about": ["Keeps the last seconds: F8 writes a vertical clip with a caption and a slow replay. Nothing leaves the computer.", "Garde les dernières secondes : F8 écrit un clip vertical avec une légende et un ralenti. Rien ne quitte l'ordinateur."],
		"autoload": "Clips",
		"better": ["feel"],
		"how": ["F8 while playing, or Clips.save(\"caption\")", "Clips.mark()  # the moment the slow replay shows; the feel brick does it for explosions, deaths and victories", "shape = tall, wide or square"],
	},
	"challenge": {
		"title": ["Challenge of the day", "Défi du jour"],
		"about": ["The same draw for everybody today, a result in emoji to paste anywhere, and trophies for silly things. Without a server.", "Le même tirage pour tout le monde aujourd'hui, un résultat en émojis à coller partout, et des trophées pour des bêtises. Sans serveur."],
		"autoload": "Challenge",
		"better": ["feel", "clips"],
		"how": ["var luck := Challenge.random(\"level\")  # the same for everybody today", "Challenge.finish(score, [2, 1, 0, 3])  # 0 missed, 1 close, 2 good, 3 perfect", "Challenge.copy()  # the result, ready to paste"],
	},
	"voices": {
		"title": ["Babble voices", "Voix rigolotes"],
		"about": ["Characters who babble while their text appears, each with their own voice, and speech bubbles that follow them.", "Des personnages qui baragouinent pendant que leur texte s'affiche, chacun avec sa voix, et des bulles qui les suivent."],
		"autoload": "Voices",
		"syllables": true,
		"how": ["Voices.bubble($Npc, \"Hello! Have you seen my duck?\")", "Voices.say(text, \"Marcel\", $Label)  # types the text in a Label", "await Voices.finished"],
	},
	"playground": {
		"title": ["Playground", "Bac à sable"],
		"about": ["A small place of plain shapes, in 2D and in 3D, to try the bricks. Delete it when you are done.", "Un petit lieu de formes simples, en 2D et en 3D, pour essayer les briques. À supprimer ensuite."],
		"needs": ["movement"],
		"better": ["feel", "party", "clips"],
		"how": ["Play res://bricks/playground/playground_3d.tscn or playground_2d.tscn"],
	},
}

# Keys by place on the keyboard: WASD here is ZQSD on a French one.
const INPUTS := {
	"move_left": [[KEY_A, KEY_LEFT], JOY_BUTTON_DPAD_LEFT, [JOY_AXIS_LEFT_X, -1.0]],
	"move_right": [[KEY_D, KEY_RIGHT], JOY_BUTTON_DPAD_RIGHT, [JOY_AXIS_LEFT_X, 1.0]],
	"move_up": [[KEY_W, KEY_UP], JOY_BUTTON_DPAD_UP, [JOY_AXIS_LEFT_Y, -1.0]],
	"move_down": [[KEY_S, KEY_DOWN], JOY_BUTTON_DPAD_DOWN, [JOY_AXIS_LEFT_Y, 1.0]],
	"jump": [[KEY_SPACE], JOY_BUTTON_A, []],
	"dash": [[KEY_SHIFT], JOY_BUTTON_X, []],
}


static func input_setting(action: String) -> Dictionary:
	var events := []
	for code in INPUTS[action][0]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.device = -1
		events.append(key)
	var button := InputEventJoypadButton.new()
	button.button_index = INPUTS[action][1]
	button.device = -1
	events.append(button)
	if not INPUTS[action][2].is_empty():
		var stick := InputEventJoypadMotion.new()
		stick.axis = INPUTS[action][2][0]
		stick.axis_value = INPUTS[action][2][1]
		stick.device = -1
		events.append(stick)
	return {"deadzone": 0.2, "events": events}


# What a person reads in the panel for each style and each sound.
const STYLES := {
	"cartoon": ["Cartoon", "Dessin animé"], "kazoo": ["Kazoo orchestra", "Orchestre de kazoos"], "cats": ["Choir of cats", "Chorale de chats"], "arcade": ["Arcade", "Arcade"],
	"party": ["Party", "Fête"], "chill": ["Relaxed", "Détente"], "tropical": ["Tropical", "Tropical"], "western": ["Western", "Western"], "folk": ["Village", "Village"],
	"space": ["Space", "Espace"], "mystery": ["Mystery", "Mystère"], "horror": ["Horror", "Horreur"], "epic": ["Epic", "Épique"], "boss": ["Boss", "Boss"],
}
const SOUNDS := {
	"jump": ["Jump", "Saut"], "double_jump": ["Double jump", "Double saut"], "land": ["Landing", "Atterrissage"], "step": ["Step", "Pas"], "coin": ["Coin", "Pièce"], "gem": ["Gem", "Gemme"],
	"power_up": ["Power-up", "Bonus"], "heal": ["Heal", "Soin"], "hit": ["Hit", "Coup"], "punch": ["Punch", "Coup de poing"], "slash": ["Slash", "Épée"], "hurt": ["Hurt", "Blessure"],
	"explosion": ["Explosion", "Explosion"], "shoot": ["Shot", "Tir"], "laser": ["Laser", "Laser"], "dash": ["Dash", "Ruée"], "door": ["Door", "Porte"], "chest": ["Chest", "Coffre"],
	"splash": ["Splash", "Plouf"], "win": ["Victory", "Victoire"], "lose": ["Defeat", "Défaite"],
	"click": ["Click", "Clic"], "hover": ["Hover", "Survol"], "confirm": ["Confirm", "Valider"], "cancel": ["Cancel", "Annuler"], "error": ["Error", "Erreur"], "notify": ["Notice", "Notification"], "tick": ["Tick", "Tic"], "type": ["Typing", "Frappe"],
	"boing": ["Boing", "Boing"], "pop": ["Pop", "Pop"], "splat": ["Splat", "Sploutch"], "fart": ["Fart", "Prout"], "burp": ["Burp", "Rot"], "quack": ["Quack", "Coin-coin"], "meow": ["Meow", "Miaou"], "woof": ["Woof", "Ouaf"],
	"squeak": ["Squeaky toy", "Jouet qui couine"], "slide_down": ["Whistle down", "Sifflet qui descend"], "slide_up": ["Whistle up", "Sifflet qui monte"], "sad_trombone": ["Sad trombone", "Trombone triste"], "ta_da": ["Ta-da!", "Ta-da !"],
	"drum_joke": ["Ba dum tss", "Ba-doum tss"], "air_horn": ["Air horn", "Corne de brume"], "record_scratch": ["Record scratch", "Disque rayé"], "cuckoo": ["Cuckoo", "Coucou"], "cartoon_run": ["Cartoon run", "Course de dessin animé"],
	"honk": ["Honk", "Pouet"], "laugh": ["Laugh", "Rire"], "uh_oh": ["Uh-oh", "Oh-oh"], "wow": ["Wow", "Waouh"], "gulp": ["Gulp", "Gloups"], "snore": ["Snore", "Ronflement"], "crickets": ["Crickets", "Grillons"], "zap": ["Zap", "Zap"],
}
