@tool
extends RefCounted
# What each kind of music is made of. music_composer.gd writes the notes from
# this, and music_maker.gd plays them.
#
# Patterns hold one bar of sixteen steps (or several bars, one after another):
#   drums    X loud, x normal, o soft, . nothing
#   bass     R root, 5 fifth, 8 octave, 3 third, n a step towards the next chord
#   chords   c the whole chord, 0 to 7 one note of it, from the lowest
#   -        the note before goes on
#
# Chords are [semitones above the key, kind]. `steps` layers come in at the given
# intensity, from 0 (calm) to 1 (danger).

const SCALES := {
	"major": [0, 2, 4, 5, 7, 9, 11], "minor": [0, 2, 3, 5, 7, 8, 10], "dorian": [0, 2, 3, 5, 7, 9, 10],
	"mixolydian": [0, 2, 4, 5, 7, 9, 10], "lydian": [0, 2, 4, 6, 7, 9, 11], "phrygian": [0, 1, 3, 5, 7, 8, 10],
	"harmonic": [0, 2, 3, 5, 7, 8, 11],
}
const CHORDS := {
	"M": [0, 4, 7], "m": [0, 3, 7], "7": [0, 4, 7, 10], "M7": [0, 4, 7, 11], "m7": [0, 3, 7, 10],
	"9": [0, 4, 10, 14], "m9": [0, 3, 10, 14], "M9": [0, 4, 11, 14], "6": [0, 4, 7, 9], "m6": [0, 3, 7, 9],
	"dim": [0, 3, 6], "dim7": [0, 3, 6, 9], "aug": [0, 4, 8], "sus": [0, 5, 7], "5": [0, 7, 12],
}
# How a melody moves: one bar each, x starts a note, - holds it.
const RHYTHMS := {
	"lively": ["x.x.x-x-x---x---", "x--x--x-x-x-x---", "x-x-x-x-x---....", "..x-x-x-x---x---", "x---x-x-x--x--x-", "x.xxx.x.x---x-x-"],
	"flowing": ["x-----x-x---x---", "x---x---x-------", "x-------x---x-x-", "x-----x-x-------", "x---x-x-x---x---"],
	"funky": ["x--x..x.x--x..x.", "..x.x--x..x-x---", "x.x..x..x.x-x---", "x--x--x-..x.x---"],
	"march": ["x---x-x-x---x---", "x--xx---x--xx---", "x---x---x-x-x-x-", "x--xx-x-x-------"],
	"heroic": ["x-----x-x-------", "x---x--xx-------", "x-------x--xx---", "x---x---x---x---", "x-----x-x---x---"],
	"sparse": ["x-------........", "....x-------x---", "x---x-----------", "........x---x---"],
	"driving": ["x-x-x--xx-x-x---", "x--x--x-x--x--x-", "x-x-xxx-x---x---", "x-x-x-x-x-x-x---"],
	"lazy": ["..x---x-x-----x-", "x-----x---x-----", "..x-x---....x-x-", "x---..x-x-------"],
}

const STYLES := {
	"cartoon": {
		"tempo": [118, 136], "scale": "major", "keys": [0, 5, 7], "swing": 0.12, "rhythm": "lively", "short": 0.55, "grace": 0.25,
		"a": [[[0, "M"], [0, "M"], [7, "7"], [7, "7"]], [[0, "M"], [9, "7"], [2, "7"], [7, "7"]], [[0, "M"], [4, "dim7"], [5, "M"], [7, "7"]]],
		"b": [[[5, "M"], [0, "M"], [2, "7"], [7, "7"]], [[9, "m"], [4, "7"], [9, "m"], [2, "7"]]],
		"melody": "xylophone", "double": ["clarinet", -12], "high": 79,
		"bass": ["tuba", "R---....5---...."], "chords": ["pizzicato", "....c.......c..."], "extra": ["piccolo", "7...5...4...5..."],
		"drums": {"kick": "x.......x.......", "wood": "....x.......x.x.", "hat": "..o...o...o...o."}, "fill": {"wood": "x.x.x.x.xxxxx...", "crash": "............x..."},
	},
	"kazoo": {
		"tempo": [116, 126], "scale": "major", "keys": [10, 3, 5], "swing": 0.0, "rhythm": "march", "short": 0.8, "grace": 0.15,
		"a": [[[0, "M"], [5, "M"], [0, "M"], [7, "7"]], [[0, "M"], [7, "7"], [7, "7"], [0, "M"]]],
		"b": [[[5, "M"], [0, "M"], [7, "7"], [0, "M"]], [[9, "m"], [2, "7"], [7, "M"], [7, "7"]]],
		"melody": "kazoo", "double": ["piccolo", 12], "high": 74,
		"bass": ["tuba", "R---....5---...."], "chords": ["brass", "....c.......c..."], "extra": ["piccolo", "3.4.5.4.3.4.5.7."],
		"drums": {"kick": "X.......X.......", "snare": "o..oX.oo.oooX.o.", "crash": "x..............."}, "fill": {"snare": "x.xxx.xxxxxxX...", "kick": "x...x...x...x..."},
	},
	"cats": {
		"tempo": [104, 118], "scale": "major", "keys": [0, 2, 7], "swing": 0.16, "rhythm": "flowing", "short": 0.9, "grace": 0.0,
		"a": [[[0, "M"], [9, "m"], [5, "M"], [7, "7"]], [[0, "M"], [4, "7"], [5, "M"], [7, "7"]]],
		"b": [[[2, "m"], [7, "7"], [0, "M"], [9, "7"]], [[5, "M"], [5, "m"], [0, "M"], [7, "7"]]],
		"melody": "meow", "double": ["pizzicato", 0], "high": 76,
		"bass": ["upright", "R-----5-R---5---"], "chords": ["duck", "....c.......c..."], "extra": ["musicbox", "0.2.4.2.0.2.4.2."],
		"drums": {"kick": "x.....x.x.......", "snap": "....x.......x...", "hat": "o.o.o.o.o.o.o.o."}, "fill": {"wood": "x..x..x.x.x.x...", "kick": "x.......x......."},
	},
	"arcade": {
		"tempo": [138, 156], "scale": "major", "keys": [0, 2, 9], "swing": 0.0, "rhythm": "driving", "short": 0.85, "grace": 0.0,
		"a": [[[0, "M"], [7, "M"], [9, "m"], [5, "M"]], [[9, "m"], [5, "M"], [0, "M"], [7, "M"]], [[5, "M"], [7, "M"], [4, "m"], [9, "m"]]],
		"b": [[[5, "M"], [7, "M"], [9, "m"], [9, "m"]], [[2, "m"], [7, "M"], [0, "M"], [9, "m"]]],
		"melody": "pulse", "high": 81, "bass": ["chipbass", "R.R.8.R.R.R.8.5."], "chords": ["chiparp", "0123012301230123"], "extra": ["pulse_thin", "7.5.4.5.7.5.4.5."],
		"drums": {"chipkick": "x...x...x...x...", "chipsnare": "....x.......x...", "chiphat": "x.x.x.x.x.x.x.xx"}, "fill": {"chipsnare": "x.x.xxxxx.x.xxxx", "chipkick": "x...x...x...x..."},
	},
	"party": {
		"tempo": [116, 126], "scale": "dorian", "keys": [9, 2, 4], "swing": 0.06, "rhythm": "funky", "short": 0.7, "grace": 0.0,
		"a": [[[0, "m7"], [0, "m7"], [5, "9"], [5, "9"]], [[0, "m7"], [5, "9"], [10, "M7"], [3, "M7"]], [[5, "m7"], [10, "9"], [3, "M7"], [8, "M7"]]],
		"b": [[[8, "M7"], [10, "9"], [0, "m7"], [0, "m7"]], [[5, "m7"], [0, "m7"], [2, "7"], [7, "7"]]],
		"melody": "sawlead", "double": ["brass", -12], "high": 77, "bass": ["funkbass", "R.8.R.8.R.8.R.n."], "chords": ["epiano", "..c...c...c..c.."], "extra": ["strings", "7-------6-5-4---"],
		"drums": {"kick": "X...X...X...X...", "clap": "....x.......x...", "hat": "o.x.o.x.o.x.o.xo"}, "fill": {"clap": "....x...x.x.xxxx", "kick": "X...X...X...X...", "tom": "........x.x.x.x."},
	},
	"chill": {
		"tempo": [72, 84], "scale": "major", "keys": [5, 3, 10], "swing": 0.22, "rhythm": "lazy", "short": 0.95, "grace": 0.0,
		"a": [[[0, "M9"], [9, "m9"], [2, "m9"], [7, "9"]], [[5, "M7"], [4, "m7"], [2, "m9"], [0, "M9"]], [[2, "m9"], [7, "9"], [0, "M9"], [9, "m7"]]],
		"b": [[[5, "M7"], [5, "m6"], [4, "m7"], [9, "7"]], [[9, "m9"], [2, "9"], [2, "m9"], [7, "9"]]],
		"melody": "vibes", "high": 77, "bass": ["upright", "R-----..R-5-..n-"], "chords": ["epiano", "c-----..c-----.."], "extra": ["flute", "4-------5---3---"],
		"drums": {"softkick": "x.....x...x.....", "rim": "....x.......x...", "hat": "o.o.o.oo.oo.o.o.", "dust": "x..............."}, "fill": {"softkick": "x.....x...x...x.", "rim": "....x......xx.x.", "dust": "x..............."},
	},
	"tropical": {
		"tempo": [98, 110], "scale": "major", "keys": [0, 7, 9], "swing": 0.08, "rhythm": "funky", "short": 0.7, "grace": 0.1,
		"a": [[[0, "M"], [5, "M"], [7, "M"], [5, "M"]], [[0, "M"], [7, "M"], [9, "m"], [5, "M"]]],
		"b": [[[2, "m7"], [7, "7"], [0, "M"], [9, "m"]], [[5, "M"], [7, "M"], [4, "m"], [9, "m"]]],
		"melody": "marimba", "double": ["steel", 12], "high": 79, "bass": ["upright", "R--5--8-R--5--n-"], "chords": ["guitar", "..c...c...c...c."], "extra": ["steel", "4..5..7.4..5..2."],
		"drums": {"kick": "x...x...x...x...", "shaker": "xoxoxoxoxoxoxoxo", "conga": "..o..xx...o..xxo", "clave": "x..x..x...x.x..."}, "fill": {"conga": "x.xxx.xxx.xxxxxx", "shaker": "xoxoxoxoxoxoxoxo", "kick": "x...x...x...x..."},
	},
	"western": {
		"tempo": [106, 120], "scale": "minor", "keys": [9, 4, 2], "swing": 0.0, "rhythm": "heroic", "short": 0.95, "grace": 0.3,
		"a": [[[0, "m"], [10, "M"], [8, "M"], [7, "M"]], [[0, "m"], [3, "M"], [10, "M"], [0, "m"]], [[0, "m"], [8, "M"], [3, "M"], [10, "M"]]],
		"b": [[[3, "M"], [10, "M"], [5, "m"], [7, "7"]], [[8, "M"], [3, "M"], [5, "m"], [7, "7"]]],
		"melody": "whistle", "double": ["twang", -12], "high": 79, "bass": ["twangbass", "R.....R.5.....5."], "chords": ["guitar", "..cc..cc..cc..cc"], "extra": ["trumpet", "4---5-4-2-------"],
		"drums": {"softkick": "x.......x.......", "brush": "..xx..xx..xx..xx", "tambourine": "....x.......x..."}, "fill": {"brush": "x.xxx.xxx.xxxxxx", "softkick": "x.......x......."},
	},
	"folk": {
		"tempo": [100, 114], "scale": "dorian", "keys": [2, 7, 9], "swing": 0.05, "rhythm": "lively", "short": 0.85, "grace": 0.3,
		"a": [[[0, "m"], [10, "M"], [0, "m"], [7, "m"]], [[0, "m"], [3, "M"], [10, "M"], [0, "m"]]],
		"b": [[[3, "M"], [10, "M"], [5, "M"], [0, "m"]], [[5, "M"], [0, "m"], [10, "M"], [7, "m"]]],
		"melody": "flute", "double": ["fiddle", 0], "high": 81, "bass": ["cello", "R-------5-------"], "chords": ["harp", "0.2.3.2.4.2.3.2."], "extra": ["fiddle", "2-2-4-2-3-2-4-2-"],
		"drums": {"taiko": "x.....o.x...o...", "tambourine": "..x...x...x...xo"}, "fill": {"taiko": "x..x..x.x.x.x.x.", "tambourine": "x.x.x.x.xxxxxxxx"},
	},
	"space": {
		"tempo": [82, 96], "scale": "lydian", "keys": [2, 9, 4], "swing": 0.0, "rhythm": "flowing", "short": 1.0, "grace": 0.0,
		"a": [[[0, "M9"], [2, "M"], [9, "m9"], [7, "M7"]], [[0, "M7"], [4, "m7"], [9, "m9"], [2, "M"]]],
		"b": [[[9, "m9"], [7, "M7"], [4, "m7"], [2, "M"]], [[7, "M7"], [2, "M"], [0, "M9"], [0, "M9"]]],
		"melody": "bell", "double": ["softlead", -12], "high": 81, "bass": ["subbass", "R---------------"], "chords": ["pad", "c---------------"], "extra": ["pluckarp", "0.2.4.5.4.2.3.1."],
		"drums": {"softkick": "x.........x.....", "rim": "........x.......", "shaker": "..o...o...o...o."}, "fill": {"softkick": "x.........x...x.", "tom": "........x..x..x."},
	},
	"mystery": {
		"tempo": [88, 104], "scale": "harmonic", "keys": [2, 0, 7], "swing": 0.18, "rhythm": "lazy", "short": 0.6, "grace": 0.2,
		"a": [[[0, "m6"], [0, "m6"], [8, "7"], [7, "7"]], [[0, "m"], [5, "m6"], [2, "dim7"], [7, "7"]]],
		"b": [[[5, "m6"], [0, "m6"], [8, "7"], [7, "7"]], [[3, "M"], [2, "dim7"], [5, "m"], [7, "7"]]],
		"melody": "clarinet", "double": ["musicbox", 12], "high": 72, "bass": ["upright", "R---5---3---n---"], "chords": ["pizzicato", "......c.......c."], "extra": ["celesta", "7...5...6...4..."],
		"drums": {"softkick": "x...............", "brush": "x...x.x.x...x.x.", "snap": "....x.......x..."}, "fill": {"brush": "x...x.x.x.x.xxxx", "snap": "....x.......x..."},
	},
	"horror": {
		"tempo": [58, 68], "scale": "phrygian", "keys": [0, 1, 11], "swing": 0.0, "rhythm": "sparse", "short": 1.0, "grace": 0.0,
		"a": [[[0, "m"], [1, "M"], [0, "m"], [6, "dim7"]], [[0, "m"], [8, "aug"], [1, "M"], [0, "m"]]],
		"b": [[[5, "m"], [1, "M"], [11, "dim7"], [0, "m"]], [[8, "M"], [7, "dim7"], [1, "M"], [0, "m"]]],
		"melody": "musicbox", "high": 84, "bass": ["subbass", "R---------------"], "chords": ["choir", "c---------------"], "extra": ["tremolo", "0-------3-------"],
		"drums": {"heart": "x..o............", "dust": "x..............."}, "fill": {"heart": "x..o....x..o....", "taiko": "............x..."},
	},
	"epic": {
		"tempo": [92, 108], "scale": "minor", "keys": [2, 0, 4], "swing": 0.0, "rhythm": "heroic", "short": 0.95, "grace": 0.0,
		"a": [[[0, "m"], [8, "M"], [3, "M"], [10, "M"]], [[0, "m"], [5, "m"], [8, "M"], [10, "M"]], [[0, "m"], [10, "M"], [8, "M"], [7, "M"]]],
		"b": [[[8, "M"], [10, "M"], [3, "M"], [0, "m"]], [[5, "m"], [0, "m"], [8, "M"], [7, "M"]]],
		"melody": "horn", "double": ["strings", 12], "high": 74, "bass": ["cello", "R---R---R---R-n-"], "chords": ["strings", "c---------------"], "extra": ["spiccato", "0.0.2.0.3.0.2.0."],
		"drums": {"taiko": "X..x..x.X..x....", "snare": "........o.oo..oo", "crash": "x..............."}, "fill": {"taiko": "X.x.X.x.X.xxXxxx", "snare": "....ooooxxxxXXXX"},
	},
	"boss": {
		"tempo": [148, 168], "scale": "harmonic", "keys": [4, 2, 0], "swing": 0.0, "rhythm": "driving", "short": 0.85, "grace": 0.0,
		"a": [[[0, "m"], [0, "m"], [8, "M"], [7, "M"]], [[0, "m"], [1, "M"], [0, "m"], [11, "dim7"]], [[0, "m"], [3, "M"], [8, "M"], [7, "7"]]],
		"b": [[[5, "m"], [0, "m"], [8, "M"], [7, "7"]], [[8, "M"], [10, "M"], [0, "m"], [7, "7"]]],
		"melody": "trumpet", "double": ["sawlead", 0], "high": 76, "bass": ["drivebass", "RRRR8RRR5RRR8R5n"], "chords": ["power", "c-..c-..c--.c-.."], "extra": ["spiccato", "0213021302130213"],
		"drums": {"kick": "X.x.X...X.x.X.x.", "snare": "....X.......X..o", "hat": "x.x.x.x.x.x.x.x.", "crash": "x..............."}, "fill": {"snare": "X.xxX.xxXxxxXxxx", "kick": "X...X...X...X...", "tom": "..x...x...x...x."},
	},
}

# How the layers come in. `drums` before the melody would hide the tune, and the
# last one is kept for danger.
const STEPS := {"chords": 0.0, "melody": 0.15, "bass": 0.3, "drums": 0.5, "extra": 0.8}

# General MIDI, for the .mid file: the same tune in any music program.
const PROGRAMS := {
	"xylophone": 13, "marimba": 12, "vibes": 11, "musicbox": 10, "celesta": 8, "bell": 14, "steel": 114, "clarinet": 71,
	"flute": 73, "piccolo": 72, "whistle": 78, "kazoo": 65, "meow": 53, "duck": 109, "trumpet": 56, "horn": 60, "brass": 61,
	"tuba": 58, "strings": 48, "spiccato": 45, "tremolo": 44, "fiddle": 40, "cello": 42, "pizzicato": 45, "harp": 46,
	"guitar": 24, "twang": 26, "twangbass": 34, "upright": 32, "funkbass": 33, "drivebass": 38, "subbass": 39, "epiano": 4,
	"pad": 89, "choir": 52, "power": 30, "pulse": 80, "pulse_thin": 80, "chipbass": 80, "chiparp": 80, "sawlead": 81,
	"softlead": 82, "pluckarp": 88,
}
const DRUM_KEYS := {
	"kick": 36, "softkick": 35, "chipkick": 36, "heart": 35, "snare": 38, "chipsnare": 40, "brush": 40, "clap": 39, "snap": 39,
	"hat": 42, "chiphat": 42, "crash": 49, "wood": 76, "rim": 37, "clave": 75, "shaker": 70, "tambourine": 54, "conga": 63,
	"tom": 47, "taiko": 41,
}
