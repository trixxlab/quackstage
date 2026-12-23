@tool
extends RefCounted
# Splits what separates two versions of a text into small independent changes,
# and finds the fewest of them that still cause a failure.

const MAX_EDITS := 500
const MAX_PAIRED_LINES := 40


# [{"start": line in before, "after_start": line in after, "removed", "added"}]
static func changes(before: PackedStringArray, after: PackedStringArray) -> Array[Dictionary]:
	var first := 0
	while first < before.size() and first < after.size() and before[first] == after[first]: first += 1
	var last := 0
	while last < before.size() - first and last < after.size() - first and before[-1 - last] == after[-1 - last]: last += 1
	var left := before.slice(first, before.size() - last)
	var right := after.slice(first, after.size() - last)
	var result: Array[Dictionary] = []
	for block in _blocks(left, right):
		var change := {"start": first + block[0], "after_start": first + block[2], "removed": left.slice(block[0], block[1]), "added": right.slice(block[2], block[3])}
		# Lines edited side by side are separate changes: one of them may be innocent.
		var count: int = change.removed.size()
		if count > 1 and count == change.added.size() and count <= MAX_PAIRED_LINES:
			for index in count:
				if change.removed[index] != change.added[index]: result.append({"start": change.start + index, "after_start": change.after_start + index, "removed": change.removed.slice(index, index + 1), "added": change.added.slice(index, index + 1)})
		else: result.append(change)
	return result


static func apply(before: PackedStringArray, chosen: Array) -> PackedStringArray:
	var result := PackedStringArray()
	var line := 0
	for change in chosen:
		result.append_array(before.slice(line, change.start))
		result.append_array(change.added)
		line = change.start + change.removed.size()
	result.append_array(before.slice(line))
	return result


# Myers' algorithm. Returns [[left from, left to, right from, right to], …].
static func _blocks(left: PackedStringArray, right: PackedStringArray) -> Array:
	var n := left.size()
	var m := right.size()
	if n == 0 and m == 0: return []
	if n == 0 or m == 0: return [[0, n, 0, m]]
	var limit := mini(n + m, MAX_EDITS)
	var reach := PackedInt32Array()
	reach.resize(2 * limit + 3)
	var history: Array[PackedInt32Array] = []
	var found := -1
	for depth in limit + 1:
		history.append(reach.duplicate())
		for k in range(-depth, depth + 1, 2):
			var at := k + limit + 1
			var x := reach[at + 1] if k == -depth or (k != depth and reach[at - 1] < reach[at + 1]) else reach[at - 1] + 1
			var y := x - k
			while x < n and y < m and left[x] == right[y]:
				x += 1
				y += 1
			reach[at] = x
			if x >= n and y >= m:
				found = depth
				break
		if found >= 0: break
	# Too different to be worth comparing: one change covers everything.
	if found < 0: return [[0, n, 0, m]]
	var matches: Array[Vector2i] = []
	var x := n
	var y := m
	for depth in range(found, -1, -1):
		reach = history[depth]
		var k := x - y
		var at := k + limit + 1
		var down := k == -depth or (k != depth and reach[at - 1] < reach[at + 1])
		var from_x := 0 if depth == 0 else (reach[at + 1] if down else reach[at - 1])
		var from_y := 0 if depth == 0 else from_x - (k + 1 if down else k - 1)
		while x > from_x and y > from_y and left[x - 1] == right[y - 1]:
			x -= 1
			y -= 1
			matches.append(Vector2i(x, y))
		x = from_x
		y = from_y
	matches.reverse()
	matches.append(Vector2i(n, m))
	var blocks := []
	x = 0
	y = 0
	for match_at in matches:
		if match_at.x > x or match_at.y > y: blocks.append([x, match_at.x, y, match_at.y])
		x = match_at.x + 1
		y = match_at.y + 1
	return blocks


# Delta debugging (Zeller). `test` receives lists of positions and returns the
# index of the first list that still fails, or -1. The full list is known to fail.
static func smallest(count: int, test: Callable) -> Array:
	var current := range(count)
	var parts := 2
	while current.size() > 1:
		var candidates := []
		var size := current.size()
		for part in parts:
			@warning_ignore("integer_division")
			candidates.append(current.slice(size * part / parts, size * (part + 1) / parts))
		if parts > 2:
			for part in parts:
				var without: Array = candidates[part]
				candidates.append(current.filter(func(item): return item not in without))
		var hit: int = await test.call(candidates)
		if hit >= 0:
			current = candidates[hit]
			parts = 2 if hit < parts else maxi(parts - 1, 2)
		elif parts >= size: break
		else: parts = mini(parts * 2, size)
		parts = mini(parts, maxi(current.size(), 2))
	return current
