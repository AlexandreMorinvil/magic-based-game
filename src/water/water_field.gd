@tool
class_name WaterField
extends Node3D
## Water lying on the terrain: ponds, pools, streams, puddles. One body of matter for the whole
## arena, simulated cheaply enough that it can be splashed, drained and bent all the time.
##
## How it works (a "virtual pipes" shallow-water model, as in many terrain games):
## - The arena is divided into columns, one per terrain grid column (1/3 m). Each column holds a
##   depth of water resting on the ground (`ground`: the height of the terrain there, read from
##   the VoxelTerrain). The water surface is the ground plus the depth.
## - Between neighbouring columns, water flows through a "pipe" whose flow speeds up while one
##   surface is higher than the other and keeps its momentum, so the water sloshes, makes waves
##   and runs downhill. A column never gives more than it holds, and water only ever moves from
##   one column to the next, so the total amount never changes: what drains out of a pond is in
##   the hole it drained into.
## - The columns are grouped in tiles of 16 x 16. A tile where the water has come to rest goes to
##   sleep and costs nothing until something disturbs it (water added or taken, the ground dug
##   under it, a rock falling in, water arriving from a neighbour). A pond at rest is free.
## - The ground of a column follows the terrain as it is dug, filled and cut.
## - Water can lie at several heights in one column. The column's water open to the sky (a pond, a
##   puddle on top of a hill) is its main cell, the one the grid of pipes joins. Each enclosed space
##   in the column (a tunnel, a cave, a hole through a wall, the space under an overhang) is a cell
##   of its own, with a floor and a ceiling, that can hold water too: a flooded tunnel under a pond.
##   Links join cells of neighbouring columns wherever their spaces meet (at least MIN_GAP high), and
##   carry water like pipes through the opening between them. A full enclosed cell holds its water
##   under pressure (SLOT), so water pushed into a flooded tunnel rises up a shaft at its other end
##   to the level of the water pushing it.
## - Rocks and characters in the water push it aside (they raise the water around them by what
##   they displace) and make waves when they move. Rocks are held up a little (buoyancy: they
##   sink more slowly) and slowed down (drag): see PhysicalObject. Characters wade and swim: see
##   GameCharacter.
## - Water reaching a ledge (FALL_HEIGHT) falls off it: it pours over the edge at the rate of a weir,
##   whatever lies below, so it stays deep right up to the edge.
##
## Limits of the model: each enclosed space holds one body of water, resting on its floor (no air
## trapped under water against a ceiling), and a waterfall is drawn as a straight sheet from the
## edge down to the next column, not an arc.
##
## Water taken out of it (by water magic, later) becomes a body of water in the air (LiquidBody)
## that carries its volume and gives it back where each of its parcels lands: see take() and add(). Water lying in a hollow of matter
## that is lifted out of the terrain (a stone tank cut free) goes with it, held in the rock (see
## WaterPocket, take_resting_on()). Presentation (WaterSurface, Vfx)
## reads the field and its signals; it never changes it.

## The water changed in these tiles (indices) since they were last drawn: they must be redrawn.
signal stepped(tiles: PackedInt32Array)
## Something hit the water or burst out of it (presentation only): where, and how hard.
signal splashed(at: Vector3, details: Dictionary)
## Enclosed water now lies `count` - 1 spaces deep under the open water somewhere: more decks must be
## drawn (see deck_cells()).
signal decks_changed(count: int)

## Mass of one cubic metre of water (kg/m³). A game value on the same scale as the terrain's
## matter (TerrainMaterials.DENSITIES), which is far lighter than real rock: water is about 40%
## as dense as the rock, as in reality, so rocks sink, a little lighter than in the air.
const DENSITY := 40.0
## Columns per side of a tile (the unit that sleeps and wakes).
const TILE := 16
## Rows of a tile (of TILE) whose ground is read each physics tick until every tile is read
## (_read_in_background()). In a running game a whole tile took 1.4 to 5 ms, 4 rows about 1 ms
## (and at most 3.5 ms, with the tile's links). The arena's 106 tiles not read at the start take
## about 7 s.
const BACKGROUND_ROWS := 4
## No ground is read in the background on a tick whose step took longer than this (ms): water is
## running, and the reading waits for a quieter tick.
const BUSY_MS := 1.0
## While water runs fast somewhere (a broken wall pouring out), it is simulated every physics tick
## (60 times a second): with longer steps, fast water crosses too much of a column per step and
## starts to tremble. Once no column's surface rises or falls faster than SLOW_RATE (m/s) (waves,
## a slow trickle), it is simulated every other tick, with steps twice as long: half the cost.
const SLOW_RATE := 0.25
## It is redrawn every DRAW_TICKS ticks; the drawing blends between them.
const DRAW_TICKS := 2
const GRAVITY := 9.8
## Share of its flow a pipe keeps after a second (the rest is lost to the water's own turbulence).
const DAMPING := 0.6
## The bed slows running water down, the more the faster and the shallower it runs: each second, a
## pipe loses DRAG × (the water's speed (m/s) / its depth (m)) of its flow (the Chézy formula; DRAG
## is g/C², no unit). A thin sheet rushing down a slope is held back about as much as by a fixed
## friction, while water levelling out slowly (a puddle spreading, a pond evening out) hardly feels
## it, so it does level out instead of stopping in steps.
const DRAG := 0.03
## Water shallower than this (m) is levelled by DRAG alone: the settling rules below (SETTLE_...),
## made for the last ripples on a pond, would stop a puddle before it has spread out.
const SETTLE_DEPTH := 0.03
## The flow through a pipe grows with the depth of the water in it, up to this depth (m). With
## MAX_SPEED, it keeps the water from crossing more than a quarter of a column per step: beyond
## that the simulation would start to tremble.
const MAX_FLOW_DEPTH := 1.6
## Fastest the water may run (m/s).
const MAX_SPEED := 2.4
## Surfaces closer than this (m) count as level: the water stops instead of trembling.
const TENSION := 0.0004
## A sleeping tile is only woken by a neighbour whose surface differs from its own by more than
## this (m) somewhere along their border (or by water arriving onto dry ground): more than the
## little differences tiles are left with when they fall asleep, or two neighbours would keep waking
## each other up. And only if the water would cross that border fast enough to count as moving
## (faster than SLEEP_RATE, see _flows_faster()): a thin film trickling down a bank lets the tiles
## around it sleep, and then doesn't wake them again: it stays where it is, a wet bank.
const WAKE_HEAD := 0.005
## Where the ground drops by more than FALL_HEIGHT (m) from one column to the next (a ledge, the edge
## of a pit, a hole in a wall above a ditch) and the water below the ledge is lower than the ledge,
## the water falls off it: it pours over the edge at the rate of a weir, which depends only on how
## deep it stands on the ledge, h (m): WEIR × √(g h) × h m³/s per metre of edge (the water leaves
## the edge at about the speed of a wave in water that deep). Whatever lies below doesn't pull it
## faster, so the water on the ledge keeps its depth up to the edge instead of being sucked down
## into a steep slope. Gentler slopes than FALL_HEIGHT per column run as usual.
const FALL_HEIGHT := 0.2
const WEIR := 1.0
## Water running out through an opening (a link) runs at least this share of the depth it stands in
## the opening on the side it comes from (the critical depth over a weir).
const WEIR_DEPTH := 2.0 / 3.0
## Water doesn't spread onto dry ground unless its surface is this much higher (m): spilt water
## stops as a puddle about a centimetre deep instead of thinning out forever. Only the edge of the
## water clings like this: inside it, a thin sheet levels out like deep water, so more water poured
## into a puddle pushes its edge further out instead of heaping up in the middle.
const PUDDLE_DEPTH := 0.012
## Less water than this (m) in a column counts as none.
const WET := 0.0002
## Once no column of a tile rises or falls faster than SETTLE_RATE (m/s), its pipes between surfaces
## less than SETTLE_HEAD (m) apart keep only SETTLE_KEEP of their flow after a second: the last
## small ripples die out within a second instead of sloshing on for half a minute (the shader's
## ripples keep the surface alive). Water running down a slope or out of a hole keeps going.
const SETTLE_RATE := 0.03
const SETTLE_HEAD := 0.006
const SETTLE_KEEP := 0.002
## In a settling tile, surfaces closer than this (m) count as level: a trickle over a sill or out of
## a pond stops once there is almost nothing left to run, instead of dribbling on for minutes.
const SETTLE_TENSION := 0.002
## A tile goes to sleep after SLEEP_TIME seconds in which no column rose or fell faster than
## SLEEP_RATE (m/s). Slow enough that a puddle about a centimetre deep has spread out and stopped
## sloshing first.
const SLEEP_RATE := 0.006
const SLEEP_TIME := 0.5
## Gaps in a column thinner than this (m) are ignored: water can't get through.
const MIN_GAP := 0.12
## A full enclosed cell (a flooded tunnel) holds its water under pressure, as if a narrow slot rose
## from its ceiling, SLOT times the column's area (the Preissmann slot): water pushed into it raises
## its head 1/SLOT times faster than in the open. The pressure pushes the water on (up a shaft at
## the other end of the tunnel), and the little extra it holds is real water, so none is made.
const SLOT := 0.05
## An enclosed cell about to be full fills in one step no more than this share of the way to the
## head of the water pushing into it (its head then moves so fast that more would overshoot).
const EVEN_SHARE := 0.5
## Where the ground changes around a full enclosed cell (a tunnel filled in), water squeezed into it
## beyond this pressure head (m) is pushed up into the space above.
const MAX_SQUEEZE_HEAD := 4.0
## A point more than this (m) below the floor of the space it is under is inside the ground: it is in
## none of the water (the rock beside a tunnel isn't in the pond above).
const LEVEL_REACH := 1.0
## Most decks of enclosed water drawn under the open water (more are simulated, not drawn).
const MAX_DECKS := 4
## Ground height given to columns outside the water's area: a wall nothing flows into.
const WALL := 10000.0
## Most columns one fill() may flood (a basin that leaks into the whole arena is an error).
const FILL_LIMIT := 40000
## Rocks and characters falling into the water faster than this (m/s) splash.
const SPLASH_SPEED := 2.0
## Share (no unit) of its horizontal momentum that water landing on the field (a pour, a thrown
## slug) passes on to the water it lands in, which then runs on that way. The rest is lost to the
## splash.
const LANDING_PUSH := 0.5
## Characters push water aside as a cylinder this wide (m radius) and tall (m).
const CHARACTER_RADIUS := 0.3
const CHARACTER_HEIGHT := 1.8

## The terrain the water rests on.
var terrain: VoxelTerrain
## Columns along x and z, including a ring of wall columns all round.
var size := Vector2i.ZERO
## Tiles along x and z.
var tiles := Vector2i.ZERO
## World x and z of column (0, 0).
var origin := Vector2.ZERO
## Width of a column (m), the terrain's grid spacing.
var cell_size := 1.0 / 3.0
## Per cell: height of the floor the water rests on (m), how deep the water is (m), how much of the
## water's height is taken by rocks or characters standing in it (m), and the height of the ceiling
## over it (m; INF for water open to the sky). Cell c < size.x × size.y is column c's open water;
## the cells after those are enclosed spaces (see _column_cells).
var ground := PackedFloat32Array()
var depth := PackedFloat64Array()
var obstacle := PackedFloat32Array()
var ceiling := PackedFloat32Array()
## Flow (m³/s) from each column's open water to its neighbour's in +x and in +z.
var flow_x := PackedFloat32Array()
var flow_z := PackedFloat32Array()
## Links between cells of neighbouring columns, other than two columns' open water (the pipes
## above): the cells (`link_a` in the column with the lower index), the bottom and top of the
## opening between them (m), the flow from a to b (m³/s), and 1 if b's column is the next in +x, 2
## in +z, 0 if the link is unused.
var link_a := PackedInt32Array()
var link_b := PackedInt32Array()
var link_low := PackedFloat32Array()
var link_high := PackedFloat32Array()
var link_flow := PackedFloat32Array()
var link_axis := PackedByteArray()
## Time the water took this physics tick (ms: its step and any ground read in the background; 0
## when it did neither), and on average over the last second or so.
var tick_ms := 0.0
var average_ms := 0.0

var _area := 1.0 / 9.0
## Share of its flow a pipe loses each second to damping, as a rate (1/s): -ln(DAMPING).
static var _damping_loss := -log(DAMPING)
## Per cell: share (0..1) of its planned outflow it can afford this step.
var _limit := PackedFloat32Array()
## Number of columns (size.x × size.y): the first cell of the enclosed ones.
var _columns := 0
## Per enclosed cell: its column, and the deck it is drawn in (1 for the highest enclosed space of
## its column, 2 for the next one down...; 0 for open water and cells not drawn).
var _cell_column := PackedInt32Array()
var _cell_deck := PackedByteArray()
## Columns with enclosed spaces: their cells, lowest first.
var _column_cells: Dictionary[int, PackedInt32Array] = {}
var _free_cells := PackedInt32Array()
## Columns with links: the links of their cells.
var _column_links: Dictionary[int, PackedInt32Array] = {}
## Per link: the tile of a's column, which steps it, and the tile of b's column if it is another
## one (-1 if not).
var _link_owner := PackedInt32Array()
var _link_other := PackedInt32Array()
var _free_links := PackedInt32Array()
## Per tile: the links it steps (link -> true), and the links of other tiles that reach into it.
var _tile_links: Array[Dictionary] = []
var _tile_foreign: Array[Dictionary] = []
## Per cell: its planned outflow through links this step (m³/s).
var _link_out := PackedFloat32Array()
## Per deck (index deck - 1): the cell drawn in it for each column (-1: none), and per tile how
## many of its columns have one.
var _deck_cells: Array[PackedInt32Array] = []
var _deck_tiles: Array[PackedInt32Array] = []
## Water in enclosed cells when mark_initial() was called: [column, floor, depth] each.
var _initial_enclosed: Array[PackedFloat64Array] = []
## Per tile: 1 once its ground has been read from the terrain.
var _tile_ready := PackedByteArray()
## Per tile: 1 once it and the tiles around it have been read (_ready_around() has nothing to do).
var _around_ready := PackedByteArray()
## Number of tiles whose ground has not been read yet.
var _unread := 0
## Tile the background reader looks at next (_read_in_background()).
var _read_cursor := 0
## Tile the background reader is reading (-1: none), and the first of its rows not read yet.
var _reading_tile := -1
var _reading_row := 0
## Per tile: 1 if it had been read when mark_initial() was called. reset() keeps only those read.
var _initial_ready := PackedByteArray()
var _awake := PackedByteArray()
var _awake_list := PackedInt32Array()
## Per tile: how long its water has been almost still (s).
var _quiet := PackedFloat32Array()
## Per tile: the fastest any of its columns rose or fell at the last step (m/s).
var _motion := PackedFloat32Array()
## Every awake tile is calm enough to be simulated every other tick.
var _slow := false
## Columns whose terrain changed since the last step.
var _stale: Dictionary[int, bool] = {}
## Terrain column of water column (0, 0).
var _column_offset := Vector2i.ZERO
var _bedrock_layer := 0
var _initial_depth := PackedFloat64Array()
var _total := 0.0
var _tick := 0
## Counts the enclosed cells given out and given back (a DrawPlan made before a change is remade).
var _layout := 0
## Tiles that changed since they were last drawn.
var _undrawn: Dictionary[int, bool] = {}
var _last_motion: Dictionary[int, float] = {}
## Columns where something stands in the water: column -> height it takes (m).
var _obstacle_cells: Dictionary[int, float] = {}
## The deepest each body (instance id) has been in the water since it went in (m, 0 while it is out
## of it), and the height of its bottom at the last step (to know how fast it moves, even when
## magic moves it).
var _body_depths: Dictionary[int, float] = {}
var _body_bottoms: Dictionary[int, float] = {}
## The room each body (instance id) took in the water at the last step: [columns, heights]. A rock
## lying still keeps it without being measured again.
var _body_room: Dictionary[int, Array] = {}
var _world: World


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		_world = World.of(self)


func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint() or terrain == null:
		return
	_tick += 1
	tick_ms = 0.0
	if not _slow:
		step(1.0 / Engine.physics_ticks_per_second)
	elif _tick % 2 == 0:
		step(2.0 / Engine.physics_ticks_per_second)
	if _unread > 0 and tick_ms < BUSY_MS:
		var started := Time.get_ticks_usec()
		_read_in_background()
		tick_ms += (Time.get_ticks_usec() - started) / 1000.0
	average_ms = lerpf(average_ms, tick_ms, 0.05)
	if _tick % DRAW_TICKS == 0 and not _undrawn.is_empty():
		var tile_list := PackedInt32Array(_undrawn.keys())
		_undrawn.clear()
		stepped.emit(tile_list)


## Lays the water over `source`, covering the area `area` (world x and z, metres). It starts
## dry: fill() floods basins.
func setup(source: VoxelTerrain, area: Rect2) -> void:
	terrain = source
	var grid := terrain.grid
	cell_size = grid.spacing
	_area = cell_size * cell_size
	_bedrock_layer = maxi(ceili((terrain.bedrock_height - grid.origin.y) / cell_size), 0)
	# The water's columns are the terrain's grid columns inside the area, in whole tiles, with one
	# more all round (walls).
	var first := Vector2i(ceili((area.position.x - grid.origin.x) / cell_size), ceili((area.position.y - grid.origin.z) / cell_size))
	first = first.max(Vector2i.ONE)
	var wanted := Vector2i(ceili(area.size.x / cell_size), ceili(area.size.y / cell_size))
	var room := Vector2i(grid.size.x - 1, grid.size.z - 1) - first
	tiles = Vector2i(mini(ceili(wanted.x / float(TILE)), room.x / TILE), mini(ceili(wanted.y / float(TILE)), room.y / TILE))
	size = tiles * TILE + Vector2i(2, 2)
	_column_offset = first - Vector2i.ONE
	origin = Vector2(grid.origin.x + _column_offset.x * cell_size, grid.origin.z + _column_offset.y * cell_size)
	var count := size.x * size.y
	_columns = count
	ground = PackedFloat32Array()
	ground.resize(count)
	ground.fill(WALL)
	depth = PackedFloat64Array()
	depth.resize(count)
	obstacle = PackedFloat32Array()
	obstacle.resize(count)
	ceiling = PackedFloat32Array()
	ceiling.resize(count)
	ceiling.fill(INF)
	flow_x = PackedFloat32Array()
	flow_x.resize(count)
	flow_z = PackedFloat32Array()
	flow_z.resize(count)
	_limit = PackedFloat32Array()
	_limit.resize(count)
	_limit.fill(1.0)
	_link_out = PackedFloat32Array()
	_link_out.resize(count)
	_cell_column = PackedInt32Array()
	_cell_column.resize(count)
	_cell_deck = PackedByteArray()
	_cell_deck.resize(count)
	_free_cells.clear()
	_column_cells.clear()
	_clear_links()
	_deck_cells.clear()
	_deck_tiles.clear()
	var tile_count := tiles.x * tiles.y
	_tile_ready = PackedByteArray()
	_tile_ready.resize(tile_count)
	_around_ready = PackedByteArray()
	_around_ready.resize(tile_count)
	_unread = tile_count
	_read_cursor = 0
	_reading_tile = -1
	_initial_ready = PackedByteArray()
	_awake = PackedByteArray()
	_awake.resize(tile_count)
	_quiet = PackedFloat32Array()
	_quiet.resize(tile_count)
	_motion = PackedFloat32Array()
	_motion.resize(tile_count)
	_tile_links.clear()
	_tile_foreign.clear()
	for t in tile_count:
		_tile_links.append({})
		_tile_foreign.append({})
	_awake_list.clear()
	_stale.clear()
	_obstacle_cells.clear()
	_body_depths.clear()
	_total = 0.0
	if not terrain.changed.is_connected(_on_terrain_changed):
		terrain.changed.connect(_on_terrain_changed)


## Floods the basin around `at` with water up to `level` (m): every cell connected to it (through
## pipes and links) whose floor is below that level. Enclosed spaces under that level fill up under
## pressure. Returns the volume added (m³).
func fill(at: Vector3, level: float) -> float:
	var column := cell_of(at)
	if column < 0:
		return 0.0
	_ensure_ready(column)
	var start := _cell_for(column, at.y)
	if ground[start] >= level:
		return 0.0
	var seen: Dictionary[int, bool] = {start: true}
	var stack := PackedInt32Array([start])
	var flooded := PackedInt32Array()
	while not stack.is_empty():
		var c := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		flooded.append(c)
		if flooded.size() > FILL_LIMIT:
			push_warning("WaterField.fill: the basin at %s leaks; nothing was filled." % at)
			return 0.0
		var col := column_of_cell(c)
		if c < _columns:
			for n: int in [c - 1, c + 1, c - size.x, c + size.x]:
				_ensure_ready(n)
		else:
			_ensure_ready(col)
		for n in _neighbour_cells(c, level):
			if not seen.has(n):
				seen[n] = true
				stack.append(n)
	var added := 0.0
	for c in flooded:
		var wanted := float(level - ground[c])
		if level > ceiling[c]:
			wanted = ceiling[c] - ground[c] + (level - ceiling[c]) * SLOT
		if wanted > depth[c]:
			added += (wanted - depth[c]) * _area
			depth[c] = wanted
	_total += added
	return added


## The cells water in cell `c` up to `level` (m) reaches next: neighbours whose floor is below it,
## through an opening whose bottom is below it.
func _neighbour_cells(c: int, level: float) -> PackedInt32Array:
	var result := PackedInt32Array()
	if c < _columns:
		for n: int in [c - 1, c + 1, c - size.x, c + size.x]:
			if ground[n] < level:
				result.append(n)
	var listed: PackedInt32Array = _column_links.get(column_of_cell(c), PackedInt32Array())
	for l in listed:
		var other := link_b[l] if link_a[l] == c else (link_a[l] if link_b[l] == c else -1)
		if other >= 0 and link_low[l] < level and ground[other] < level:
			result.append(other)
	return result


## Remembers the water as it is now: reset() returns to it.
func mark_initial() -> void:
	_initial_depth = depth.slice(0, _columns)
	_initial_ready = _tile_ready.duplicate()
	_initial_enclosed.clear()
	for column: int in _column_cells:
		for c in _column_cells[column]:
			if depth[c] > 0.0:
				_initial_enclosed.append(PackedFloat64Array([column, ground[c], depth[c]]))


## Restores the water as it was when mark_initial() was called, on the terrain as it is now
## (reset the terrain first).
func reset() -> void:
	if terrain == null:
		return
	depth.fill(0.0)
	if _initial_depth.size() == _columns:
		for c in _columns:
			depth[c] = _initial_depth[c]
	flow_x.fill(0.0)
	flow_z.fill(0.0)
	obstacle.fill(0.0)
	_limit.fill(1.0)
	_link_out.fill(0.0)
	# The enclosed spaces are found again as the ground is read.
	for column: int in _column_cells.keys():
		_set_decks(column, PackedInt32Array())
		for c in _column_cells[column]:
			_free_cell(c)
	_column_cells.clear()
	_clear_links()
	for t in _tile_links.size():
		_tile_links[t] = {}
		_tile_foreign[t] = {}
	_obstacle_cells.clear()
	_body_depths.clear()
	_body_bottoms.clear()
	_body_room.clear()
	_stale.clear()
	for t in _awake_list:
		_awake[t] = 0
		_quiet[t] = 0.0
	_awake_list.clear()
	_slow = false
	_undrawn.clear()
	# The tiles read since mark_initial() go back to unread (and dry: they were dry then), so a reset
	# reads no more ground than the start did; the background reader reads them again after.
	var forgotten := PackedInt32Array()
	if _initial_ready.size() == _tile_ready.size():
		for t in _tile_ready.size():
			if _tile_ready[t] == 1 and _initial_ready[t] == 0:
				_forget_tile(t)
				forgotten.append(t)
	if _reading_tile >= 0:
		_wall_tile(_reading_tile) # Half read by the background reader: from its first row again.
		_reading_tile = -1
	_around_ready.fill(0)
	_read_cursor = 0
	var ready := ready_tiles()
	for t in ready:
		_read_tile_ground(t, true)
	for entry in _initial_enclosed:
		var column := int(entry[0])
		depth[_cell_for(column, entry[1] + 0.001)] += entry[2]
	_total = measure_volume()
	# The forgotten tiles are drawn too: dry.
	var drawn := ready.duplicate()
	drawn.append_array(forgotten)
	stepped.emit(drawn)

#region Queries

## The water column at world point `at` (only x and z count), or -1 outside the water's area.
func cell_of(at: Vector3) -> int:
	var x := roundi((at.x - origin.x) / cell_size)
	var z := roundi((at.z - origin.y) / cell_size)
	if x < 1 or z < 1 or x > size.x - 2 or z > size.y - 2:
		return -1
	return z * size.x + x


## The cell whose water is at world point `at`: in the column under it, the space it is in, or, if it
## is inside the ground, the space above it (unless that is more than LEVEL_REACH up: then -1, as
## outside the water's area).
func cell_at(at: Vector3) -> int:
	var column := cell_of(at)
	if column < 0:
		return -1
	return _cell_near(column, at.y)


## The cell of `column` whose water is at height `y` (see cell_at()), or -1.
func _cell_near(column: int, y: float) -> int:
	var c := _cell_for(column, y)
	return c if y >= ground[c] - LEVEL_REACH else -1


## The column a cell is in.
func column_of_cell(c: int) -> int:
	return c if c < _columns else _cell_column[c]


## The enclosed cells of a column, lowest first (empty for most columns).
func enclosed_cells(column: int) -> PackedInt32Array:
	return _column_cells.get(column, PackedInt32Array())


## The cell of `column` whose space is at height `y`, or the first one above it if `y` is inside the
## ground: the open water if there is no enclosed space higher up.
func _cell_for(column: int, y: float) -> int:
	if not _column_cells.has(column):
		return column
	for c in _column_cells[column]:
		if y < ceiling[c]:
			return c
	return column


## World position of a cell's column centre, at the height of its water surface.
func cell_position(c: int) -> Vector3:
	var column := column_of_cell(c)
	var x := column % size.x
	var z := column / size.x
	return Vector3(origin.x + x * cell_size, surface_of(c), origin.y + z * cell_size)


## Height of the water surface in a cell (m), or -INF if it is dry. A full enclosed space's water
## reaches its ceiling.
func surface_of(c: int) -> float:
	if c < 0 or depth[c] <= WET:
		return -INF
	return minf(ground[c] + obstacle[c] + depth[c], ceiling[c])


## Height of the water surface at `at` (m), or -INF where there is no water: in the space `at` is in
## (see cell_at()).
func level_at(at: Vector3) -> float:
	return surface_of(cell_at(at))


## PROTOTYPE (prototype/mesh-water): the top of what lies in the column under `at`, for water
## running over it (WaterWave): its open water's surface, or its ground where it is dry. WALL outside
## the water's area.
func top_at(at: Vector3) -> float:
	var column := cell_of(at)
	if column < 0:
		return WALL
	if _unread > 0:
		_ensure_ready(column)
	return ground[column] + obstacle[column] + depth[column]


## Depth of water at `at` (m), 0 where there is none (see cell_at()).
func depth_at(at: Vector3) -> float:
	var c := cell_at(at)
	if c < 0 or depth[c] <= WET:
		return 0.0
	return minf(depth[c], ceiling[c] - ground[c] - obstacle[c])


## Deck (see deck_cells()) that cell `c` is drawn in: 0 for open water.
func deck_of(c: int) -> int:
	return 0 if c < _columns else _cell_deck[c]


## Decks of water that can be drawn: 1 (the open water) and one more for each enclosed space under
## it somewhere (up to MAX_DECKS).
func deck_count() -> int:
	return _deck_cells.size() + 1


## The enclosed cells drawn in deck `deck` (1: the highest enclosed space of each column, 2: the one
## under it...), per column (-1 where there is none).
func deck_cells(deck: int) -> PackedInt32Array:
	return _deck_cells[deck - 1]


## Number of columns of tile `t` with a cell in deck `deck`.
func deck_tile_count(deck: int, t: int) -> int:
	return _deck_tiles[deck - 1][t]


## Flow (m³/s) through cell `c`'s links into the next column in +x (`axis` 1) or +z (2).
func link_flow_out(c: int, axis: int) -> float:
	var sum := 0.0
	var listed: PackedInt32Array = _column_links.get(column_of_cell(c), PackedInt32Array())
	for l in listed:
		if link_a[l] == c and link_axis[l] == axis:
			sum += link_flow[l]
	return sum


## Highest water surface (m) at the columns within `radius` of (x, z) of `at` (its centre and four
## points around it), or -INF if they are all dry. What a body that far across is floating in.
func level_near(at: Vector3, radius: float) -> float:
	var best := level_at(at)
	if radius > cell_size * 0.5:
		for offset: Vector3 in [Vector3(radius, 0.0, 0.0), Vector3(-radius, 0.0, 0.0), Vector3(0.0, 0.0, radius), Vector3(0.0, 0.0, -radius)]:
			best = maxf(best, level_at(at + offset))
	return best


## Highest water surface (m) at four points `radius` away from (x, z) of `at`, or at `at` itself if
## those are all dry; -INF if there is no water. What a body that wide is standing or floating in:
## the water right under it is lifted by the room the body takes in it.
func level_around(at: Vector3, radius: float) -> float:
	var best := -INF
	for offset: Vector3 in [Vector3(radius, 0.0, 0.0), Vector3(-radius, 0.0, 0.0), Vector3(0.0, 0.0, radius), Vector3(0.0, 0.0, -radius)]:
		best = maxf(best, level_at(at + offset))
	return best if best > -INF else level_at(at)


func is_underwater(at: Vector3) -> bool:
	return at.y < level_at(at)


## The first point where the segment from `from` to `to` meets the water surface from above:
## {"position", "normal", "depth" (of the water there), "cell"}, or empty.
func intersect_ray(from: Vector3, to: Vector3) -> Dictionary:
	var length := from.distance_to(to)
	if length < 0.001:
		return {}
	var step_length := cell_size * 0.5
	var steps := ceili(length / step_length)
	var previous := from
	var was_above := from.y > level_at(from)
	for i in range(1, steps + 1):
		var point := from.lerp(to, float(i) / steps)
		var above := point.y > level_at(point)
		if was_above and not above:
			# Narrow it down between the last point above the water and this one.
			var low := previous
			var high := point
			for k in 6:
				var middle := (low + high) * 0.5
				if middle.y > level_at(middle):
					low = middle
				else:
					high = middle
			var c := cell_at(high)
			var hit := Vector3(high.x, surface_of(c), high.z)
			return {"position": hit, "normal": Vector3.UP, "depth": depth_at(high), "cell": c}
		was_above = above
		previous = point
	return {}


## Total volume of water in the field (m³), kept up to date as water is added and taken.
func total_volume() -> float:
	return _total


## Total volume of water (m³), counted column by column (slower; for checks).
func measure_volume() -> float:
	var sum := 0.0
	for value in depth:
		sum += value
	return sum * _area


## Volume of water (m³) in the columns inside a box (x and z), counting the cells whose water reaches
## into the box's heights.
func volume_in(box: AABB) -> float:
	var first := Vector2i(maxi(ceili((box.position.x - origin.x) / cell_size), 1), maxi(ceili((box.position.z - origin.y) / cell_size), 1))
	var last := Vector2i(mini(floori((box.end.x - origin.x) / cell_size), size.x - 2), mini(floori((box.end.z - origin.y) / cell_size), size.y - 2))
	var sum := 0.0
	var low := box.position.y
	var high := box.end.y
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var column := z * size.x + x
			if _column_cells.has(column):
				for c in _column_cells[column]:
					if depth[c] > 0.0 and ground[c] <= high and surface_of(c) >= low:
						sum += depth[c]
			if depth[column] > 0.0 and ground[column] <= high and ground[column] + obstacle[column] + depth[column] >= low:
				sum += depth[column]
	return sum * _area


## Volume (m³) of the water's room taken by rocks and characters standing in it.
func displaced_volume() -> float:
	var sum := 0.0
	for c: int in _obstacle_cells:
		sum += obstacle[c]
	return sum * _area


func awake_tile_count() -> int:
	return _awake_list.size()


## Tiles whose ground has not been read yet (read in the background for a few seconds after the
## start or a reset: each is redrawn, dry, once read).
func unread_tile_count() -> int:
	return _unread


## Tiles whose ground has been read from the terrain (all others are dry).
func ready_tiles() -> PackedInt32Array:
	var result := PackedInt32Array()
	for t in _tile_ready.size():
		if _tile_ready[t] == 1:
			result.append(t)
	return result


## Share (0..1) of the way from the water as it was drawn before to as it was drawn last, for
## drawing it between the two.
func step_fraction() -> float:
	var ticks := float(_tick % DRAW_TICKS) + Engine.get_physics_interpolation_fraction()
	return clampf(ticks / DRAW_TICKS, 0.0, 1.0)


## First and last column (x, z, inclusive) of a tile.
func tile_columns(t: int) -> Rect2i:
	var tx := t % tiles.x
	var tz := t / tiles.x
	return Rect2i(1 + tx * TILE, 1 + tz * TILE, TILE, TILE)

#endregion

#region Taking and adding water

## Takes up to `volume` m³ of water from the columns within `radius` of (x, z) of `at`, more where
## it is deeper and nearer the middle. Returns the volume really taken (less where there is less
## water). The hole it leaves refills from around: a dip and waves.
func take(at: Vector3, radius: float, volume: float) -> float:
	if terrain == null or volume <= 0.0:
		return 0.0
	var cells := PackedInt32Array()
	var weights := PackedFloat32Array()
	var total_weight := 0.0
	for column in _columns_within(at, radius):
		# The water in the space `at` is in (just under it: `at` is on the surface).
		var c := _cell_for(column, at.y - 0.05)
		if depth[c] <= WET or ground[c] > at.y + 0.4:
			continue
		var offset := Vector2(cell_position(c).x - at.x, cell_position(c).z - at.z)
		var weight := float(depth[c]) * (1.0 - minf(offset.length_squared() / (radius * radius), 0.95))
		cells.append(c)
		weights.append(weight)
		total_weight += weight
	if total_weight <= 0.0:
		return 0.0
	var taken := 0.0
	for k in cells.size():
		var c := cells[k]
		var share := minf(volume * weights[k] / total_weight, float(depth[c]) * _area)
		depth[c] -= share / _area
		taken += share
		_wake_cell(c)
	_total -= taken
	return taken


## The cells water is taken from round a point, found once (see plan_draw()), so that taking from
## them again and again (water drawn up over a few seconds) costs a loop over them, not a search.
class DrawPlan:
	extends RefCounted
	var at := Vector3.ZERO
	var radius := 0.0
	## The cells, how much each gives (as in take(): the less the further out) and their tiles.
	var cells := PackedInt32Array()
	var falloff := PackedFloat32Array()
	var tiles := PackedInt32Array()
	## WaterField._layout when it was made.
	var layout := -1


## The cells take(`at`, `radius`, ...) would take from (wet or not yet), for take_planned().
func plan_draw(at: Vector3, radius: float) -> DrawPlan:
	var plan := DrawPlan.new()
	plan.at = at
	plan.radius = radius
	plan.layout = _layout
	if terrain == null:
		return plan
	var tile_set: Dictionary[int, bool] = {}
	for column in _columns_within(at, radius):
		var c := _cell_for(column, at.y - 0.05)
		if ground[c] > at.y + 0.4:
			continue
		var x := column % size.x
		var z := column / size.x
		var offset := Vector2(origin.x + x * cell_size - at.x, origin.y + z * cell_size - at.z)
		plan.cells.append(c)
		plan.falloff.append(1.0 - minf(offset.length_squared() / (radius * radius), 0.95))
		tile_set[(z - 1) / TILE * tiles.x + (x - 1) / TILE] = true
	plan.tiles = PackedInt32Array(tile_set.keys())
	return plan


## Takes up to `volume` m³ from the cells of `plan` as take() would (more where it is deeper and
## nearer the middle); remade first if the enclosed cells changed since. Returns the volume taken.
func take_planned(plan: DrawPlan, volume: float) -> float:
	if terrain == null or volume <= 0.0:
		return 0.0
	if plan.layout != _layout:
		var fresh := plan_draw(plan.at, plan.radius)
		plan.cells = fresh.cells
		plan.falloff = fresh.falloff
		plan.tiles = fresh.tiles
		plan.layout = fresh.layout
	var cells := plan.cells
	var falloff := plan.falloff
	var n := cells.size()
	var total_weight := 0.0
	for k in n:
		var d := depth[cells[k]]
		if d > WET:
			total_weight += d * falloff[k]
	if total_weight <= 0.0:
		return 0.0
	var taken := 0.0
	var per_weight := volume / total_weight
	for k in n:
		var c := cells[k]
		var d := depth[c]
		if d <= WET:
			continue
		var share := minf(per_weight * d * falloff[k], d * _area)
		depth[c] = d - share / _area
		taken += share
	for t in plan.tiles:
		_wake(t)
	_total -= taken
	return taken


## Pours `volume` m³ of water onto the ground around (x, z) of `at`, spread over `radius` m (more
## in the middle). Columns whose ground is well above `at` (a wall it hit) get none. The water then
## runs where the ground takes it: into a pond (waves), downhill, or it stays as a puddle. Water
## landing with a `velocity` (m/s) also pushes the water there the way it was moving (_push()).
func add(at: Vector3, volume: float, radius: float, velocity := Vector3.ZERO) -> void:
	if terrain == null or volume <= 0.0:
		return
	radius = maxf(radius, cell_size)
	var cells := PackedInt32Array()
	var weights := PackedFloat32Array()
	var total_weight := 0.0
	# The columns within `radius` (as _columns_within(), written out here: add() is called often).
	var sx := size.x
	var reach := ceili(radius / cell_size)
	var center_x := roundi((at.x - origin.x) / cell_size)
	var center_z := roundi((at.z - origin.y) / cell_size)
	var limit := (radius + cell_size * 0.5) * (radius + cell_size * 0.5)
	var spread := radius * radius
	var landing := at.y - 0.05
	var too_high := at.y + 0.4
	var middle := Vector2(at.x, at.z)
	var first_x := maxi(center_x - reach, 1)
	var last_x := mini(center_x + reach, sx - 2)
	for z in range(maxi(center_z - reach, 1), mini(center_z + reach, size.y - 2) + 1):
		var dz := origin.y + z * cell_size - at.z
		var row_z := origin.y + z * cell_size
		for x in range(first_x, last_x + 1):
			var dx := origin.x + x * cell_size - at.x
			if dx * dx + dz * dz > limit:
				continue
			var column := z * sx + x
			if _unread > 0:
				_ensure_ready(column)
			# Into the space it lands in (just under `at`: it lands on the ground or the water).
			var c := _cell_for(column, landing) if _column_cells.has(column) else column
			if ground[c] + obstacle[c] > too_high or ground[c] >= WALL:
				continue
			# (Rounded through a Vector2, as cell_position() rounds it.)
			var offset := Vector2(origin.x + x * cell_size, row_z) - middle
			var weight := 1.0 - minf(offset.length_squared() / spread, 0.9)
			cells.append(c)
			weights.append(weight)
			total_weight += weight
	if total_weight <= 0.0:
		# Nowhere near: give it to the nearest column of the area.
		var nearest := _nearest_cell(at)
		_ensure_ready(nearest)
		cells = PackedInt32Array([_cell_for(nearest, landing)])
		weights = PackedFloat32Array([1.0])
		total_weight = 1.0
	var woken := -1
	for k in cells.size():
		var c := cells[k]
		depth[c] += volume * weights[k] / total_weight / _area
		# Its tile woken (once: the cells are near each other, mostly in the same tile).
		var column := column_of_cell(c)
		var t := (column / sx - 1) / TILE * tiles.x + (column % sx - 1) / TILE
		if t != woken:
			_wake(t)
			woken = t
	_total += volume
	if velocity.x != 0.0 or velocity.z != 0.0:
		_push(cells, weights, volume * LANDING_PUSH / total_weight, velocity)


## Water landing in `cells` (the columns add() poured it into, in shares `weights` × `share` m³)
## with `velocity` passes its horizontal momentum on: each column's share goes into the flows of
## the pipes on either side of it, half each, so its water runs on that way. Only flows change, so
## the volume stays exact (_update_limit() keeps a column from giving more than it holds).
##
## The water in a pipe carries momentum DENSITY × cell_size × flow (the column's mass, cell_size²
## × depth × DENSITY, times its speed, flow / (cell_size × depth)), so `share` m³ arriving at
## `velocity` adds share × velocity / cell_size to the flows. No pipe runs faster than MAX_SPEED
## (what is over is lost, like the splash). Pipes into a wall get nothing; tiles across a pipe that
## changed are woken, so the flow never runs into a sleeping tile.
func _push(cells: PackedInt32Array, weights: PackedFloat32Array, share: float, velocity: Vector3) -> void:
	var sx := size.x
	var push := Vector2(velocity.x, velocity.z) * (share * 0.5 / cell_size)
	var speed_cap := MAX_SPEED * cell_size
	var woken := -1
	for k in cells.size():
		var c := cells[k]
		if c >= _columns:
			continue # Enclosed water: it lands without pushing.
		var qx := push.x * weights[k]
		var qz := push.y * weights[k]
		# Its pipes: from c - 1 and from c along x, then from c - sx and from c along z.
		for p in 4:
			var a := c - 1 if p == 0 else (c - sx if p == 2 else c)
			var b := a + (1 if p < 2 else sx)
			if ground[a] >= WALL or ground[b] >= WALL:
				continue
			var cap := speed_cap * (depth[a] + depth[b]) * 0.5
			if p < 2:
				flow_x[a] = clampf(flow_x[a] + qx, -cap, cap)
			else:
				flow_z[a] = clampf(flow_z[a] + qz, -cap, cap)
			# The tile across the pipe woken (once in a row; not a wall, so inside the area).
			var other := a if b == c else b
			var t := (other / sx - 1) / TILE * tiles.x + (other % sx - 1) / TILE
			if t != woken:
				_wake(t)
				woken = t


## Volume of water (m³) lying on `matter` (a grid in world space): in the columns over it whose
## water rests on a solid part of it. For matter just taken out of the terrain (a stone tank cut
## free), before the water reads the ground again on its next step: until then the water still
## lies where it lay.
func volume_resting_on(matter: VoxelGrid) -> float:
	var sum := 0.0
	for c in _columns_on(matter):
		sum += depth[c]
	return sum * _area


## Takes up to `limit` m³ of the water lying on `matter` (see volume_resting_on()), the same share
## from each column. Returns the volume taken.
func take_resting_on(matter: VoxelGrid, limit: float) -> float:
	var cells := _columns_on(matter)
	var lying := 0.0
	for c in cells:
		lying += depth[c]
	lying *= _area
	if lying <= 0.0 or limit <= 0.0:
		return 0.0
	var share := minf(limit / lying, 1.0)
	var taken := 0.0
	for c in cells:
		var amount := float(depth[c]) * share
		depth[c] -= amount
		taken += amount * _area
		_wake_cell(c)
	_total -= taken
	return taken


## Adds `volumes[k]` m³ of water to the column under `points[k]`, each to that column alone (water
## left in a hollow of the ground, where a rock holding it settled into it).
func add_to_columns(points: PackedVector3Array, volumes: PackedFloat32Array) -> void:
	if terrain == null:
		return
	for k in points.size():
		if volumes[k] <= 0.0:
			continue
		var column := cell_of(points[k])
		if column < 0:
			column = _nearest_cell(points[k])
		_ensure_ready(column)
		var c := _cell_for(column, points[k].y)
		depth[c] += volumes[k] / _area
		_total += volumes[k]
		_wake_cell(c)


## The wet columns over `matter` whose water rests on a solid part of it.
func _columns_on(matter: VoxelGrid) -> PackedInt32Array:
	var result := PackedInt32Array()
	if terrain == null or matter == null:
		return result
	var box := matter.get_bounds()
	var first_x := maxi(ceili((box.position.x - origin.x) / cell_size), 1)
	var first_z := maxi(ceili((box.position.z - origin.y) / cell_size), 1)
	var last_x := mini(floori((box.end.x - origin.x) / cell_size), size.x - 2)
	var last_z := mini(floori((box.end.z - origin.y) / cell_size), size.y - 2)
	for z in range(first_z, last_z + 1):
		for x in range(first_x, last_x + 1):
			var column := z * size.x + x
			var cells := PackedInt32Array([column])
			if _column_cells.has(column):
				cells.append_array(_column_cells[column])
			for c in cells:
				if depth[c] <= WET:
					continue
				var under := Vector3(origin.x + x * cell_size, ground[c] - matter.spacing * 0.4, origin.y + z * cell_size)
				if matter.sample(under) > 0.0:
					result.append(c)
	return result


## The columns of the area within `radius` of (x, z) of `at` (their ground read from the terrain).
func _columns_within(at: Vector3, radius: float) -> PackedInt32Array:
	var result := PackedInt32Array()
	var reach := ceili(radius / cell_size)
	var center_x := roundi((at.x - origin.x) / cell_size)
	var center_z := roundi((at.z - origin.y) / cell_size)
	var limit := (radius + cell_size * 0.5) * (radius + cell_size * 0.5)
	for z in range(maxi(center_z - reach, 1), mini(center_z + reach, size.y - 2) + 1):
		for x in range(maxi(center_x - reach, 1), mini(center_x + reach, size.x - 2) + 1):
			var dx := origin.x + x * cell_size - at.x
			var dz := origin.y + z * cell_size - at.z
			if dx * dx + dz * dz <= limit:
				var c := z * size.x + x
				if _unread > 0:
					_ensure_ready(c)
				result.append(c)
	return result


func _nearest_cell(at: Vector3) -> int:
	var x := clampi(roundi((at.x - origin.x) / cell_size), 1, size.x - 2)
	var z := clampi(roundi((at.z - origin.y) / cell_size), 1, size.y - 2)
	return z * size.x + x

#endregion

#region Simulation

## Advances the water by `dt` seconds.
func step(dt: float) -> void:
	var started := Time.get_ticks_usec()
	_refresh_stale_ground()
	_update_bodies(dt)
	_wake_across_borders()
	if _awake_list.is_empty():
		tick_ms = (Time.get_ticks_usec() - started) / 1000.0
		return
	var active := _awake_list.duplicate()
	# The links to step: those of awake tiles whose other end is awake too.
	var links := PackedInt32Array()
	for t in active:
		for l: int in _tile_links[t]:
			var other := _link_other[l]
			if other < 0 or _awake[other] == 1:
				links.append(l)
	for t in active:
		_update_flow(t, dt)
	var giving := _update_links(links, dt)
	for t in active:
		_update_limit(t, dt)
	_limit_linked(giving, dt)
	var link_motion := _transfer_links(links, dt)
	var asleep := PackedInt32Array()
	var fastest := 0.0
	for t in active:
		var rate := maxf(_transfer(t, dt), link_motion.get(t, 0.0)) / dt
		_last_motion[t] = rate
		fastest = maxf(fastest, rate)
		if rate < SLEEP_RATE:
			_quiet[t] += dt
			if _quiet[t] >= SLEEP_TIME:
				asleep.append(t)
		else:
			_quiet[t] = 0.0
	_slow = fastest < SLOW_RATE
	for t in asleep:
		_sleep(t)
	for t in active:
		_motion[t] = _last_motion.get(t, 0.0)
	_last_motion.clear()
	for t in active:
		_undrawn[t] = true
	tick_ms = (Time.get_ticks_usec() - started) / 1000.0


## Pass 1: each pipe of the tile speeds up or slows down with the difference between the surfaces
## at its two ends. Pipes to a sleeping tile stay shut (it is woken first if water would cross).
func _update_flow(t: int, dt: float) -> void:
	var tx := t % tiles.x
	var tz := t / tiles.x
	var x0 := 1 + tx * TILE
	var z0 := 1 + tz * TILE
	var x1 := x0 + TILE
	var z1 := z0 + TILE
	var x_pipes := x1 if tx + 1 < tiles.x and _awake[t + 1] == 1 else x1 - 1
	var z_pipes := z1 if tz + 1 < tiles.y and _awake[t + tiles.x] == 1 else z1 - 1
	var sx := size.x
	var g := ground
	var o := obstacle
	var d := depth
	var fx := flow_x
	var fz := flow_z
	var accel := dt * GRAVITY
	var keep := pow(DAMPING, dt)
	# In a settling tile, pipes between almost level surfaces lose their flow fast (the last ripples),
	# and surfaces count as level sooner.
	var settling := _motion[t] < SETTLE_RATE
	var calm := pow(DAMPING * SETTLE_KEEP, dt) if settling else keep
	var level := SETTLE_TENSION if settling else TENSION
	var drag := dt * DRAG / cell_size
	var speed_cap := MAX_SPEED * cell_size
	# Over a ledge (FALL_HEIGHT), a column h m deep pours minf(weir × √h, speed_cap) × h m³/s.
	# (A surface more than its own depth above the other side's is above that side's floor.)
	var weir := WEIR * sqrt(GRAVITY) * cell_size
	for z in range(z0, z1):
		var row := z * sx
		for x in range(x0, x_pipes):
			var a := row + x
			var b := a + 1
			var da := d[a]
			var db := d[b]
			if da <= WET and db <= WET:
				fx[a] = 0.0
				continue
			var dh := (g[a] + o[a] + da) - (g[b] + o[b] + db)
			var drop := absf(dh)
			var downwind := db
			if dh <= 0.0:
				if db <= WET:
					fx[a] = 0.0
					continue
				if drop > db and g[b] - g[a] > FALL_HEIGHT:
					fx[a] = -minf(weir * sqrt(db), speed_cap) * db # Falls off b's ledge.
					continue
				downwind = da
			elif da <= WET:
				fx[a] = 0.0
				continue
			elif dh > da and g[a] - g[b] > FALL_HEIGHT:
				fx[a] = minf(weir * sqrt(da), speed_cap) * da # Falls off a's ledge.
				continue
			var mean := (da + db) * 0.5
			var q := fx[a]
			q *= (keep if drop > SETTLE_HEAD or mean < SETTLE_DEPTH else calm) / (1.0 + drag * absf(q) / (mean * mean))
			if drop > (PUDDLE_DEPTH if downwind <= WET else (level if mean >= SETTLE_DEPTH else TENSION)):
				q += accel * minf(mean, MAX_FLOW_DEPTH) * dh
			var cap := speed_cap * mean
			fx[a] = clampf(q, -cap, cap)
		if z >= z_pipes:
			continue
		for x in range(x0, x1):
			var a := row + x
			var b := a + sx
			var da := d[a]
			var db := d[b]
			if da <= WET and db <= WET:
				fz[a] = 0.0
				continue
			var dh := (g[a] + o[a] + da) - (g[b] + o[b] + db)
			var drop := absf(dh)
			var downwind := db
			if dh <= 0.0:
				if db <= WET:
					fz[a] = 0.0
					continue
				if drop > db and g[b] - g[a] > FALL_HEIGHT:
					fz[a] = -minf(weir * sqrt(db), speed_cap) * db
					continue
				downwind = da
			elif da <= WET:
				fz[a] = 0.0
				continue
			elif dh > da and g[a] - g[b] > FALL_HEIGHT:
				fz[a] = minf(weir * sqrt(da), speed_cap) * da
				continue
			var mean := (da + db) * 0.5
			var q := fz[a]
			q *= (keep if drop > SETTLE_HEAD or mean < SETTLE_DEPTH else calm) / (1.0 + drag * absf(q) / (mean * mean))
			if drop > (PUDDLE_DEPTH if downwind <= WET else (level if mean >= SETTLE_DEPTH else TENSION)):
				q += accel * minf(mean, MAX_FLOW_DEPTH) * dh
			var cap := speed_cap * mean
			fz[a] = clampf(q, -cap, cap)


## Pass 2: the share of its planned outflow each column can afford (it can't give more than it
## holds).
func _update_limit(t: int, dt: float) -> void:
	var rect := tile_columns(t)
	var sx := size.x
	var d := depth
	var fx := flow_x
	var fz := flow_z
	var k := _limit
	var area := _area
	for z in range(rect.position.y, rect.end.y):
		var row := z * sx
		for x in range(rect.position.x, rect.end.x):
			var i := row + x
			var have := d[i] * area
			if have <= 0.0:
				k[i] = 0.0 # Nothing to give.
				continue
			var out := (maxf(fx[i], 0.0) + maxf(fz[i], 0.0) - minf(fx[i - 1], 0.0) - minf(fz[i - sx], 0.0)) * dt
			k[i] = 1.0 if out <= have else have / out
	# (Column 0 and row 0 are walls: their pipes are always shut, so i - 1 and i - sx are safe.)


## Pass 3: moves the water through the tile's pipes. Returns the most any column gained or lost
## through them (m).
func _transfer(t: int, dt: float) -> float:
	var rect := tile_columns(t)
	var sx := size.x
	var d := depth
	var fx := flow_x
	var fz := flow_z
	var k := _limit
	var scale := dt / _area
	# The most moved each way (comparing is cheaper than maxf(absf()) on every pipe).
	var most := 0.0
	var least := 0.0
	for z in range(rect.position.y, rect.end.y):
		var row := z * sx
		for x in range(rect.position.x, rect.end.x):
			var i := row + x
			var q := fx[i]
			if q != 0.0:
				var amount: float
				if q > 0.0:
					q *= k[i]
					amount = q * scale
					if amount > most:
						most = amount
				else:
					q *= k[i + 1]
					amount = q * scale
					if amount < least:
						least = amount
				fx[i] = q
				d[i] -= amount
				d[i + 1] += amount
			q = fz[i]
			if q != 0.0:
				var amount: float
				if q > 0.0:
					q *= k[i]
					amount = q * scale
					if amount > most:
						most = amount
				else:
					q *= k[i + sx]
					amount = q * scale
					if amount < least:
						least = amount
				fz[i] = q
				d[i] -= amount
				d[i + sx] += amount
	return maxf(most, -least)


## Pass 1 for links: each link's flow speeds up or slows down with the difference between the heads
## of its two cells, through the part of the opening their water reaches (as _update_flow(), with
## the opening for the pipe). Water reaching an opening whose sill is more than FALL_HEIGHT above
## the floor on the other side, where the water is below the sill, pours over it at the weir rate.
## A full enclosed cell's head is its ceiling plus its pressure (SLOT); see _limit_pressure().
## Returns the cells planning to give water through links (their planned outflow in _link_out).
func _update_links(links: PackedInt32Array, dt: float) -> PackedInt32Array:
	var giving := PackedInt32Array()
	if links.is_empty():
		return giving
	var g := ground
	var o := obstacle
	var d := depth
	var top := ceiling
	var la := link_a
	var lb := link_b
	var lf := link_flow
	var out := _link_out
	var accel := dt * GRAVITY
	var keep := pow(DAMPING, dt)
	var calm := pow(DAMPING * SETTLE_KEEP, dt)
	var drag := dt * DRAG / cell_size
	var speed_cap := MAX_SPEED * cell_size
	var weir := WEIR * sqrt(GRAVITY) * cell_size
	# Enclosed cells water runs into (cell -> true).
	var filling := {}
	for l in links:
		var a := la[l]
		var b := lb[l]
		var da := d[a]
		var db := d[b]
		if da <= WET and db <= WET:
			lf[l] = 0.0
			continue
		var low := link_low[l]
		var opening := link_high[l] - low
		var ca := top[a]
		var cb := top[b]
		var ta := g[a] + o[a] + da
		var tb := g[b] + o[b] + db
		var ha := ta if ta <= ca else ca + (ta - ca) / SLOT
		var hb := tb if tb <= cb else cb + (tb - cb) / SLOT
		# How high each side's water stands in the opening.
		var wa := clampf(minf(ta, ca) - low, 0.0, opening) if da > WET else 0.0
		var wb := clampf(minf(tb, cb) - low, 0.0, opening) if db > WET else 0.0
		var dh := ha - hb
		var up_w := wa if dh > 0.0 else wb
		if up_w <= WET:
			lf[l] = 0.0 # The water that would run is below the opening.
			continue
		var down := b if dh > 0.0 else a
		var down_w := wb if dh > 0.0 else wa
		var q: float
		if down_w <= 0.0 and low - g[down] > FALL_HEIGHT:
			q = minf(weir * sqrt(up_w), speed_cap) * up_w # Pours over the sill.
			if dh < 0.0:
				q = -q
		else:
			# Through an opening, the water runs at least as deep as over a weir (2/3 of what stands
			# in it on the side it comes from), even where it is shallower on the other side.
			var mean := maxf((wa + wb) * 0.5, up_w * WEIR_DEPTH)
			var drop := absf(dh)
			q = lf[l]
			var settling := _motion[_link_owner[l]] < SETTLE_RATE
			q *= (keep if drop > SETTLE_HEAD or mean < SETTLE_DEPTH or not settling else calm) / (1.0 + drag * absf(q) / (mean * mean))
			if drop > (PUDDLE_DEPTH if d[down] <= WET else (SETTLE_TENSION if settling and mean >= SETTLE_DEPTH else TENSION)):
				q += accel * minf(mean, MAX_FLOW_DEPTH) * dh
			var cap := speed_cap * mean
			q = clampf(q, -cap, cap)
		lf[l] = q
		if q != 0.0:
			# An enclosed cell this fills may be full by the end of the step: check it below.
			var taker := b if q > 0.0 else a
			if taker >= _columns and not filling.has(taker):
				filling[taker] = true
	if not filling.is_empty():
		_limit_pressure(links, filling, dt)
	for l in links:
		var q := lf[l]
		if q != 0.0:
			var giver := link_a[l] if q > 0.0 else link_b[l]
			if out[giver] == 0.0:
				giving.append(giver)
			out[giver] += absf(q)
	return giving


## Keeps enclosed cells from filling past the water pushing into them: once full, a cell's head
## rises 1/SLOT times faster than its water, so the flows planned into it in one step could lift it
## far above the head of the water feeding it, and it would push back as hard (pressure swinging
## back and forth). A cell taking more than it gives is allowed to fill only up to EVEN_SHARE of the
## way to the highest head pushing into it: the flows into it are scaled down. Water running through
## a full cell (as much out as in) isn't held back. Two passes, as scaling the flows into one cell
## changes what the cell feeding it gives.
func _limit_pressure(links: PackedInt32Array, filling: Dictionary, dt: float) -> void:
	var lf := link_flow
	for pass_number in 2:
		var gained := {}
		var given := {}
		var pushed := {}
		for l in links:
			var q := lf[l]
			if q == 0.0:
				continue
			var giver := link_a[l] if q > 0.0 else link_b[l]
			var taker := link_b[l] if q > 0.0 else link_a[l]
			if filling.has(taker):
				gained[taker] = gained.get(taker, 0.0) + absf(q)
				pushed[taker] = maxf(pushed.get(taker, -INF), head_of(giver))
			if filling.has(giver):
				given[giver] = given.get(giver, 0.0) + absf(q)
		var scales := {}
		for c: int in gained:
			var inflow: float = gained[c]
			var outflow: float = given.get(c, 0.0)
			if inflow <= outflow:
				continue
			var floor_height := ground[c] + obstacle[c]
			var room := ceiling[c] - floor_height
			var have := depth[c]
			if floor_height + have + (inflow - outflow) * dt / _area <= ceiling[c]:
				continue # Still not full by the end of the step.
			# Depth (m) at which its head would reach the highest head pushing into it.
			var target: float = pushed[c]
			var full := room + maxf(target - ceiling[c], 0.0) * SLOT if target > ceiling[c] else target - floor_height
			var allowed := maxf(full - have, 0.0) * EVEN_SHARE * _area / dt
			scales[c] = clampf((outflow + allowed) / inflow, 0.0, 1.0)
		if scales.is_empty():
			return
		for l in links:
			var q := lf[l]
			if q == 0.0:
				continue
			var taker := link_b[l] if q > 0.0 else link_a[l]
			if scales.has(taker):
				lf[l] = q * float(scales[taker])


## The head of the water in a cell (m): its surface, or for a full enclosed cell, its ceiling plus
## its pressure (see SLOT).
func head_of(c: int) -> float:
	var top := ground[c] + obstacle[c] + depth[c]
	return top if top <= ceiling[c] else ceiling[c] + (top - ceiling[c]) / SLOT


## Pass 2 for links: the share of its planned outflow (through pipes and links) each cell giving
## through links can afford. Clears _link_out.
func _limit_linked(giving: PackedInt32Array, dt: float) -> void:
	var sx := size.x
	var fx := flow_x
	var fz := flow_z
	for c in giving:
		var planned := _link_out[c]
		_link_out[c] = 0.0
		if c < _columns:
			planned += maxf(fx[c], 0.0) + maxf(fz[c], 0.0) - minf(fx[c - 1], 0.0) - minf(fz[c - sx], 0.0)
		var have := depth[c] * _area
		var out := planned * dt
		_limit[c] = 0.0 if have <= 0.0 else (1.0 if out <= have else have / out)


## Pass 3 for links: moves the water through them. Returns, per tile with a link that moved water,
## the most a cell gained or lost through its links (m).
func _transfer_links(links: PackedInt32Array, dt: float) -> Dictionary:
	var moved := {}
	if links.is_empty():
		return moved
	var d := depth
	var k := _limit
	var lf := link_flow
	var scale := dt / _area
	for l in links:
		var q := lf[l]
		if q == 0.0:
			continue
		var a := link_a[l]
		var b := link_b[l]
		q *= k[a] if q > 0.0 else k[b]
		lf[l] = q
		var amount := q * scale
		d[a] -= amount
		d[b] += amount
		var size_moved := absf(amount)
		var owner := _link_owner[l]
		if size_moved > moved.get(owner, 0.0):
			moved[owner] = size_moved
		var other := _link_other[l]
		if other >= 0 and size_moved > moved.get(other, 0.0):
			moved[other] = size_moved
	return moved


## True if water would run through link `l` fast enough to count as moving (as _border_needs_flow()
## for a pipe).
func _link_needs_flow(l: int) -> bool:
	var a := link_a[l]
	var b := link_b[l]
	var da := depth[a]
	var db := depth[b]
	if da <= WET and db <= WET:
		return false
	var low := link_low[l]
	var opening := link_high[l] - low
	var ta := ground[a] + obstacle[a] + da
	var tb := ground[b] + obstacle[b] + db
	var ha := ta if ta <= ceiling[a] else ceiling[a] + (ta - ceiling[a]) / SLOT
	var hb := tb if tb <= ceiling[b] else ceiling[b] + (tb - ceiling[b]) / SLOT
	var wa := clampf(minf(ta, ceiling[a]) - low, 0.0, opening) if da > WET else 0.0
	var wb := clampf(minf(tb, ceiling[b]) - low, 0.0, opening) if db > WET else 0.0
	var dh := ha - hb
	var up_w := wa if dh > 0.0 else wb
	var down := b if dh > 0.0 else a
	if up_w <= WET or absf(dh) <= maxf(_hold(depth[down]), WAKE_HEAD):
		return false
	var fast := SLEEP_RATE * _area
	if (wb if dh > 0.0 else wa) <= 0.0 and low - ground[down] > FALL_HEIGHT:
		return fall_rate(minf(up_w, opening)) > fast
	return _flows_faster(absf(dh), (wa + wb) * 0.5, up_w, fast)


## Wakes the sleeping tiles next to awake ones where water would cross between them.
func _wake_across_borders() -> void:
	var sx := size.x
	for t in _awake_list.duplicate():
		for l: int in _tile_links[t]:
			var other := _link_other[l]
			if other >= 0 and _awake[other] == 0 and _link_needs_flow(l):
				_wake(other)
		for l: int in _tile_foreign[t]:
			var owner := _link_owner[l]
			if _awake[owner] == 0 and _link_needs_flow(l):
				_wake(owner)
		var rect := tile_columns(t)
		var tx := t % tiles.x
		var tz := t / tiles.x
		if tx > 0 and _awake[t - 1] == 0 and _border_needs_flow(rect.position.y * sx + rect.position.x, sx, -1):
			_wake(t - 1)
		if tx + 1 < tiles.x and _awake[t + 1] == 0 and _border_needs_flow(rect.position.y * sx + rect.end.x - 1, sx, 1):
			_wake(t + 1)
		if tz > 0 and _awake[t - tiles.x] == 0 and _border_needs_flow(rect.position.y * sx + rect.position.x, 1, -sx):
			_wake(t - tiles.x)
		if tz + 1 < tiles.y and _awake[t + tiles.x] == 0 and _border_needs_flow((rect.end.y - 1) * sx + rect.position.x, 1, sx):
			_wake(t + tiles.x)


## True if water would flow across a tile border: TILE columns starting at `first`, `along` apart,
## each facing its neighbour `across` away.
func _border_needs_flow(first: int, along: int, across: int) -> bool:
	var g := ground
	var o := obstacle
	var d := depth
	var fast := SLEEP_RATE * _area
	for k in TILE:
		var a := first + k * along
		var b := a + across
		var da := d[a]
		var db := d[b]
		if da <= WET and db <= WET:
			continue
		var dh := (g[a] + o[a] + da) - (g[b] + o[b] + db)
		var mean := (da + db) * 0.5
		if dh > 0.0 and da > WET and dh > maxf(_hold(db), WAKE_HEAD) and _runs_faster(a, b, dh, mean, fast):
			return true
		if dh < 0.0 and db > WET and -dh > maxf(_hold(da), WAKE_HEAD) and _runs_faster(b, a, -dh, mean, fast):
			return true
	return false


## True if the water in column `from`, its surface `head` m above the water in `to`, with `mean` m
## of water in the pipe between them, would settle at a flow into `to` faster than `rate` (m³/s):
## over a ledge at the weir rate (FALL_HEIGHT, as in _update_flow()), otherwise see _flows_faster().
func _runs_faster(from: int, to: int, head: float, mean: float, rate: float) -> bool:
	var source := depth[from]
	if head > source and ground[from] - ground[to] > FALL_HEIGHT:
		return fall_rate(source) > rate
	return _flows_faster(head, mean, source, rate)


## Flow (m³/s) of water `h` m deep pouring over a ledge one column wide (see FALL_HEIGHT and WEIR),
## no faster than MAX_SPEED.
func fall_rate(h: float) -> float:
	return minf(WEIR * sqrt(GRAVITY * h), MAX_SPEED) * cell_size * h


## How much higher (m) the water must stand on one side of a pipe to start flowing through it into
## a column holding `downwind` m. (_update_flow() has the same rule written out, for speed.)
static func _hold(downwind: float) -> float:
	return PUDDLE_DEPTH if downwind <= WET else TENSION


## True if a pipe between surfaces `head` m apart, with `mean` m of water in it, running out of a
## column holding `source` m, would settle at a flow faster than `rate` (m³/s), starting from rest:
## the flow where its pull (pass 1) is balanced by damping and drag, and no faster than MAX_SPEED
## through the water the source holds. A thin film running off a ledge settles at a trickle however
## high the ledge is.
func _flows_faster(head: float, mean: float, source: float, rate: float) -> bool:
	# Two cheap bounds first (most films fail one): the speed cap, and damping alone (drag only
	# slows it further).
	if MAX_SPEED * cell_size * minf(mean, source) <= rate:
		return false
	var pull := GRAVITY * minf(mean, MAX_FLOW_DEPTH) * head
	if pull <= rate * _damping_loss:
		return false
	# pull = loss: g·m·head = flow·(-ln DAMPING) + flow²·DRAG / (cell_size·mean²)
	var drag := DRAG / (cell_size * mean * mean)
	return 2.0 * pull / (_damping_loss + sqrt(_damping_loss * _damping_loss + 4.0 * drag * pull)) > rate


func _wake_cell(c: int) -> void:
	var column := column_of_cell(c)
	var x := column % size.x
	var z := column / size.x
	if x < 1 or z < 1 or x > size.x - 2 or z > size.y - 2:
		return
	_wake((z - 1) / TILE * tiles.x + (x - 1) / TILE)


func _wake(t: int) -> void:
	_slow = false # Something happened: it may run fast.
	if _awake[t] == 1:
		_quiet[t] = 0.0
		_motion[t] = SETTLE_RATE # Disturbed: let its waves run freely again.
		return
	_ready_around(t)
	_awake[t] = 1
	_quiet[t] = 0.0
	_motion[t] = SETTLE_RATE
	_awake_list.append(t)


## Puts a tile to sleep: its water is at rest, and every pipe into or out of it is shut.
func _sleep(t: int) -> void:
	var rect := tile_columns(t)
	var sx := size.x
	for z in range(rect.position.y, rect.end.y):
		var row := z * sx
		for x in range(rect.position.x, rect.end.x):
			flow_x[row + x] = 0.0
			flow_z[row + x] = 0.0
		flow_x[row + rect.position.x - 1] = 0.0
	for x in range(rect.position.x, rect.end.x):
		flow_z[(rect.position.y - 1) * sx + x] = 0.0
	for l: int in _tile_links[t]:
		link_flow[l] = 0.0
	for l: int in _tile_foreign[t]:
		link_flow[l] = 0.0
	_awake[t] = 0
	_quiet[t] = 0.0
	var index := _awake_list.find(t)
	if index >= 0:
		_awake_list.remove_at(index)

#endregion

#region Ground

## Reads the ground of the column `c`'s tile (and its neighbours') from the terrain, if not done.
func _ensure_ready(c: int) -> void:
	if _unread == 0:
		return
	var x := c % size.x
	var z := c / size.x
	if x < 1 or z < 1 or x > size.x - 2 or z > size.y - 2:
		return
	_ready_around((z - 1) / TILE * tiles.x + (x - 1) / TILE)


## Reads the ground of tile `t` and of the tiles around it, if not done.
func _ready_around(t: int) -> void:
	if _around_ready[t] == 1:
		return
	var tx := t % tiles.x
	var tz := t / tiles.x
	for nz in range(maxi(tz - 1, 0), mini(tz + 1, tiles.y - 1) + 1):
		for nx in range(maxi(tx - 1, 0), mini(tx + 1, tiles.x - 1) + 1):
			var n := nz * tiles.x + nx
			if _tile_ready[n] == 0:
				_read_tile(n)
	_around_ready[t] = 1


## Reads the ground of tile `t` (not read yet) from the terrain.
func _read_tile(t: int) -> void:
	_tile_ready[t] = 1
	_unread -= 1
	_read_tile_ground(t)
	# Drawn with its real floor, so the water beside it meets its ground, not a wall.
	_undrawn[t] = true


## Reads BACKGROUND_ROWS more rows of a tile not read yet (the next one after the last read this
## way), and once its last row is read, links it and counts it read. So every tile is read a few
## seconds after the start, a little each tick, and none has to be read at once while water runs
## into it (_ready_around()).
func _read_in_background() -> void:
	if _reading_tile < 0 or _tile_ready[_reading_tile] == 1:
		_reading_tile = -1
		var count := _tile_ready.size()
		for i in count:
			var t := (_read_cursor + i) % count
			if _tile_ready[t] == 0:
				_reading_tile = t
				_reading_row = 0
				break
		if _reading_tile < 0:
			return
	var t := _reading_tile
	var last := mini(_reading_row + BACKGROUND_ROWS, TILE)
	_read_tile_rows(t, _reading_row, last)
	_reading_row = last
	if last < TILE:
		return
	_tile_ready[t] = 1
	_unread -= 1
	_link_tile(t)
	_undrawn[t] = true
	_reading_tile = -1
	_read_cursor = t + 1


## Makes tile `t` unread again, as before its ground was read. Its water, links and enclosed cells
## must have been taken away first (reset()).
func _forget_tile(t: int) -> void:
	_tile_ready[t] = 0
	_unread += 1
	_wall_tile(t)


## Makes a tile's columns walls, as before their ground was read.
func _wall_tile(t: int) -> void:
	var rect := tile_columns(t)
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			ground[z * size.x + x] = WALL


## Reads the ground of a tile's columns from the terrain, and links them to their neighbours.
## `fresh`: the open water keeps its depth and the enclosed cells start dry (reset()).
func _read_tile_ground(t: int, fresh := false) -> void:
	_read_tile_rows(t, 0, TILE, fresh)
	_link_tile(t)


## Reads the ground of rows `from` to `to` (not included; 0 is the tile's first row) of tile `t`'s
## columns (_read_column()). Its links must be rebuilt after (_link_tile()).
func _read_tile_rows(t: int, from: int, to: int, fresh := false) -> void:
	var rect := tile_columns(t)
	for z in range(rect.position.y + from, rect.position.y + to):
		for x in range(rect.position.x, rect.end.x):
			_read_column(z * size.x + x, fresh)


## Rebuilds the links between a tile's columns and their neighbours (_relink_column()). Links only
## join columns of which one has enclosed spaces, so only columns with enclosed spaces or links, or
## beside one, have links to remove or make: where neither the tile nor a tile around it has any
## enclosed space, none.
func _link_tile(t: int) -> void:
	if not _enclosed_near(t):
		return
	var rect := tile_columns(t)
	var sx := size.x
	# Which of its columns, and of the ring around them, have enclosed spaces or links.
	var w := TILE + 2
	var marked := PackedByteArray()
	marked.resize(w * w)
	for z in w:
		var c := (rect.position.y - 1 + z) * sx + rect.position.x - 1
		for x in w:
			if _column_cells.has(c) or _column_links.has(c):
				marked[z * w + x] = 1
			c += 1
	for z in TILE:
		for x in TILE:
			var k := (z + 1) * w + x + 1
			if marked[k] + marked[k - 1] + marked[k + 1] + marked[k - w] + marked[k + w] > 0:
				_relink_column((rect.position.y + z) * sx + rect.position.x + x)


## True if tile `t` or a tile around it has a column with enclosed spaces.
func _enclosed_near(t: int) -> bool:
	if _deck_tiles.is_empty():
		return false
	# Every column with enclosed spaces has one in deck 1 (its highest).
	var counts := _deck_tiles[0]
	var tx := t % tiles.x
	var tz := t / tiles.x
	for nz in range(maxi(tz - 1, 0), mini(tz + 1, tiles.y - 1) + 1):
		for nx in range(maxi(tx - 1, 0), mini(tx + 1, tiles.x - 1) + 1):
			if counts[nz * tiles.x + nx] > 0:
				return true
	return false


## Reads a column's ground from the terrain: the floor of its open water, and its enclosed spaces
## (each a cell). Water already in it stays on the floor it was on, or falls onto the floor now under
## it; where that floor has been filled in, it is pushed up into the space above (unless `fresh`: see
## _read_tile_ground()). Links must be rebuilt after (_relink_column()).
func _read_column(column: int, fresh := false) -> void:
	var x := column % size.x
	var z := column / size.x
	var runs := _scan_column(x + _column_offset.x, z + _column_offset.y)
	var old: PackedInt32Array = _column_cells.get(column, PackedInt32Array())
	# The water in it, as floor and depth pairs.
	var water := PackedFloat64Array()
	if not fresh:
		for c in old:
			if depth[c] > 0.0:
				water.append_array([ground[c], depth[c]])
		if depth[column] > 0.0:
			water.append_array([ground[column], depth[column]])
		depth[column] = 0.0
	# Its spaces: between the top of each run of matter and the bottom of the next.
	var count := (runs.size() - 1) / 2
	var cells := old
	if count != old.size():
		# Its links go first (they are rebuilt after), so none is left on a cell given back.
		if _column_links.has(column):
			for l in _column_links[column].duplicate():
				_remove_link(l)
		for c in old:
			_free_cell(c)
		cells = PackedInt32Array()
		for k in count:
			cells.append(_alloc_cell(column))
	for k in count:
		var c := cells[k]
		ground[c] = runs[2 * k]
		ceiling[c] = runs[2 * k + 1]
		depth[c] = 0.0
	ground[column] = runs[runs.size() - 1]
	if count > 0:
		_column_cells[column] = cells
	else:
		_column_cells.erase(column)
	_set_decks(column, cells)
	for k in range(0, water.size(), 2):
		depth[_cell_for(column, water[k] + 0.001)] += water[k + 1]
	# Squeezed by the ground: pushed up into the space above.
	for k in count:
		var c := cells[k]
		var room := ceiling[c] - ground[c] + MAX_SQUEEZE_HEAD * SLOT
		if depth[c] > room:
			depth[cells[k + 1] if k + 1 < count else column] += depth[c] - room
			depth[c] = room


## A new enclosed cell in `column` (dry, no links).
func _alloc_cell(column: int) -> int:
	if _free_cells.is_empty():
		var old := ground.size()
		var grown := old + maxi(256, old - _columns)
		ground.resize(grown)
		depth.resize(grown)
		obstacle.resize(grown)
		ceiling.resize(grown)
		_limit.resize(grown)
		_link_out.resize(grown)
		_cell_column.resize(grown)
		_cell_deck.resize(grown)
		for c in range(grown - 1, old - 1, -1):
			ground[c] = WALL
			depth[c] = 0.0
			obstacle[c] = 0.0
			ceiling[c] = INF
			_limit[c] = 1.0
			_link_out[c] = 0.0
			_free_cells.append(c)
	var c := _free_cells[_free_cells.size() - 1]
	_free_cells.resize(_free_cells.size() - 1)
	_layout += 1
	_cell_column[c] = column
	_cell_deck[c] = 0
	depth[c] = 0.0
	obstacle[c] = 0.0
	_limit[c] = 1.0
	return c


## Gives back an enclosed cell (its water must have been moved out first; its links removed).
func _free_cell(c: int) -> void:
	_layout += 1
	depth[c] = 0.0
	obstacle[c] = 0.0
	ground[c] = WALL
	ceiling[c] = INF
	_cell_deck[c] = 0
	_free_cells.append(c)


## Puts a column's enclosed cells (lowest first) in the decks they are drawn in: the highest in deck
## 1, the next one down in deck 2...
func _set_decks(column: int, cells: PackedInt32Array) -> void:
	var t := _tile_of_column(column)
	for k in _deck_cells.size():
		if _deck_cells[k][column] >= 0:
			_deck_cells[k][column] = -1
			_deck_tiles[k][t] -= 1
	var count := cells.size()
	for i in count:
		var deck := count - i
		if deck > MAX_DECKS:
			continue
		while _deck_cells.size() < deck:
			var map := PackedInt32Array()
			map.resize(_columns)
			map.fill(-1)
			_deck_cells.append(map)
			var counts := PackedInt32Array()
			counts.resize(tiles.x * tiles.y)
			_deck_tiles.append(counts)
			decks_changed.emit(_deck_cells.size() + 1)
		_deck_cells[deck - 1][column] = cells[i]
		_deck_tiles[deck - 1][t] += 1
		_cell_deck[cells[i]] = deck


func _tile_of_column(column: int) -> int:
	return (column / size.x - 1) / TILE * tiles.x + (column % size.x - 1) / TILE


## True if the column is inside the water's area and its ground has been read.
func _is_ready_column(column: int) -> bool:
	var x := column % size.x
	var z := column / size.x
	if x < 1 or z < 1 or x > size.x - 2 or z > size.y - 2:
		return false
	return _tile_ready[_tile_of_column(column)] == 1


## Rebuilds the links between a column's cells and its four neighbours' (where either has
## enclosed spaces, or had links).
func _relink_column(column: int) -> void:
	_relink_pair(column - 1, column)
	_relink_pair(column, column + 1)
	_relink_pair(column - size.x, column)
	_relink_pair(column, column + size.x)


## Rebuilds the links between the cells of neighbouring columns `p` and `q` (q after p in +x or +z):
## one between every two of their spaces (open water and enclosed spaces, but not the two open
## waters, joined by a pipe) whose heights overlap by MIN_GAP or more.
func _relink_pair(p: int, q: int) -> void:
	var has_p := _column_cells.has(p)
	var has_q := _column_cells.has(q)
	if _column_links.has(p):
		var listed: PackedInt32Array = _column_links[p]
		for l in listed.duplicate():
			if column_of_cell(link_b[l]) == q:
				_remove_link(l)
	if not (has_p or has_q) or not _is_ready_column(p) or not _is_ready_column(q):
		return
	var axis := 1 if q - p == 1 else 2
	var cells_p: PackedInt32Array = _column_cells.get(p, PackedInt32Array()).duplicate()
	cells_p.append(p)
	var cells_q: PackedInt32Array = _column_cells.get(q, PackedInt32Array()).duplicate()
	cells_q.append(q)
	for a in cells_p:
		for b in cells_q:
			if a == p and b == q:
				continue
			var low := maxf(ground[a], ground[b])
			var high := minf(ceiling[a], ceiling[b])
			if high - low >= MIN_GAP:
				_add_link(a, b, low, high, axis)


func _add_link(a: int, b: int, low: float, high: float, axis: int) -> void:
	var l: int
	if _free_links.is_empty():
		l = link_a.size()
		link_a.append(a)
		link_b.append(b)
		link_low.append(low)
		link_high.append(high)
		link_flow.append(0.0)
		link_axis.append(axis)
		_link_owner.append(-1)
		_link_other.append(-1)
	else:
		l = _free_links[_free_links.size() - 1]
		_free_links.resize(_free_links.size() - 1)
		link_a[l] = a
		link_b[l] = b
		link_low[l] = low
		link_high[l] = high
		link_flow[l] = 0.0
		link_axis[l] = axis
	var p := column_of_cell(a)
	var q := column_of_cell(b)
	var owner := _tile_of_column(p)
	var other := _tile_of_column(q)
	_link_owner[l] = owner
	_link_other[l] = other if other != owner else -1
	_tile_links[owner][l] = true
	if other != owner:
		_tile_foreign[other][l] = true
	for column in [p, q]:
		var listed: PackedInt32Array = _column_links.get(column, PackedInt32Array())
		listed.append(l)
		_column_links[column] = listed


func _remove_link(l: int) -> void:
	for column in [column_of_cell(link_a[l]), column_of_cell(link_b[l])]:
		var listed: PackedInt32Array = _column_links[column]
		listed.remove_at(listed.find(l))
		if listed.is_empty():
			_column_links.erase(column)
		else:
			_column_links[column] = listed
	_tile_links[_link_owner[l]].erase(l)
	if _link_other[l] >= 0:
		_tile_foreign[_link_other[l]].erase(l)
	link_axis[l] = 0
	link_flow[l] = 0.0
	_free_links.append(l)


## Forgets every link.
func _clear_links() -> void:
	link_a.clear()
	link_b.clear()
	link_low.clear()
	link_high.clear()
	link_flow.clear()
	link_axis.clear()
	_link_owner.clear()
	_link_other.clear()
	_free_links.clear()
	_column_links.clear()


## The runs of matter in a terrain column, as [top 0, bottom 1, top 1, ..., bottom n, top n]
## (heights in m, lowest first). Most columns have one run: [top].
func _scan_column(gx: int, gz: int) -> PackedFloat32Array:
	var grid := terrain.grid
	var d := grid.density
	var spacing := grid.spacing
	var layer := grid.size.x * grid.size.z
	var y := grid.size.y - 1
	var i := (y * grid.size.z + gz) * grid.size.x + gx
	var above := d[i]
	var crossings := PackedFloat32Array()
	if above > 0.0:
		crossings.append(grid.origin.y + y * spacing) # Matter right to the top of the grid.
	y -= 1
	i -= layer
	while y >= _bedrock_layer:
		var value := d[i]
		if (value > 0.0) != (above > 0.0):
			crossings.append(grid.origin.y + (y + value / (value - above)) * spacing)
		above = value
		y -= 1
		i -= layer
	if above <= 0.0:
		crossings.append(grid.origin.y + _bedrock_layer * spacing) # Can't happen: bedrock stays.
	crossings.reverse()
	# Close gaps too thin for water to get through.
	var k := 0
	while 2 * k + 2 < crossings.size():
		if crossings[2 * k + 1] - crossings[2 * k] < MIN_GAP:
			crossings.remove_at(2 * k)
			crossings.remove_at(2 * k)
		else:
			k += 1
	return crossings


func _on_terrain_changed(bounds: AABB) -> void:
	if size == Vector2i.ZERO:
		return
	var first_x := maxi(floori((bounds.position.x - origin.x) / cell_size), 1)
	var first_z := maxi(floori((bounds.position.z - origin.y) / cell_size), 1)
	var last_x := mini(ceili((bounds.end.x - origin.x) / cell_size), size.x - 2)
	var last_z := mini(ceili((bounds.end.z - origin.y) / cell_size), size.y - 2)
	for z in range(first_z, last_z + 1):
		var tz := (z - 1) / TILE
		for x in range(first_x, last_x + 1):
			var t := tz * tiles.x + (x - 1) / TILE
			if _tile_ready[t] == 1:
				_stale[z * size.x + x] = true
			elif t == _reading_tile:
				_reading_row = 0 # Half read by the background reader: read again from its first row.


func _refresh_stale_ground() -> void:
	if _stale.is_empty():
		return
	for c: int in _stale:
		_read_column(c)
		_wake(_tile_of_column(c))
	for c: int in _stale:
		_relink_column(c)
	_stale.clear()

#endregion

#region Bodies in the water

## Rocks and characters standing or moving in the water take room in it (it rises around them),
## and splash when they fall in or burst out.
func _update_bodies(dt: float) -> void:
	if _world == null:
		return
	var taken: Dictionary[int, float] = {}
	var present: Dictionary[int, bool] = {}
	for child in _world.spawned.get_children():
		var object := child as PhysicalObject
		if object == null or object.is_dissolving() or object.is_queued_for_deletion():
			continue
		var id := object.get_instance_id()
		if object.sleeping and _body_room.has(id):
			# Lying still: it takes the same room as before.
			present[id] = true
			var room: Array = _body_room[id]
			var cells: PackedInt32Array = room[0]
			var heights: PackedFloat32Array = room[1]
			for k in cells.size():
				taken[cells[k]] = taken.get(cells[k], 0.0) + heights[k]
			continue
		var bounds: AABB
		var rock := object as Rock
		if rock != null:
			bounds = rock.get_world_bounds()
		else:
			var r := object.get_radius()
			bounds = AABB(object.global_position - Vector3.ONE * r, Vector3.ONE * r * 2.0)
		_add_body(id, bounds, object.get_volume(), false, object.linear_velocity, object.mass, dt, taken, present)
	for child in _world.characters.get_children():
		var character := child as GameCharacter
		if character == null or character.is_dead:
			continue
		var feet := character.global_position
		var bounds := AABB(feet - Vector3(CHARACTER_RADIUS, 0.0, CHARACTER_RADIUS), Vector3(CHARACTER_RADIUS * 2.0, CHARACTER_HEIGHT, CHARACTER_RADIUS * 2.0))
		_add_body(character.get_instance_id(), bounds, PI * CHARACTER_RADIUS * CHARACTER_RADIUS * CHARACTER_HEIGHT, true, character.velocity, character.mass, dt, taken, present)
	for c: int in _obstacle_cells:
		if not taken.has(c):
			obstacle[c] = 0.0
			_wake_cell(c)
	for c: int in taken:
		var value: float = taken[c]
		if absf(obstacle[c] - value) > 0.002:
			obstacle[c] = value
			_wake_cell(c)
		else:
			taken[c] = obstacle[c] # Small changes (a rock rocking gently) don't wake the water.
	_obstacle_cells = taken
	for id: int in _body_depths.keys():
		if not present.has(id):
			_body_depths.erase(id)
			_body_bottoms.erase(id)
			_body_room.erase(id)


## Makes room in the water for a body filling `bounds` (an ellipsoid in it, or an upright cylinder
## for a character) of `volume` m³, and splashes when it falls in or bursts out.
func _add_body(id: int, bounds: AABB, volume: float, upright: bool, velocity: Vector3, mass: float, dt: float, taken: Dictionary[int, float], present: Dictionary[int, bool]) -> void:
	var center := bounds.get_center()
	var half := bounds.size * 0.5
	# The water around it: the highest surface over and just around it.
	var first_x := maxi(floori((center.x - maxf(half.x, cell_size * 1.05) - origin.x) / cell_size), 1)
	var first_z := maxi(floori((center.z - maxf(half.z, cell_size * 1.05) - origin.y) / cell_size), 1)
	var last_x := mini(ceili((center.x + maxf(half.x, cell_size * 1.05) - origin.x) / cell_size), size.x - 2)
	var last_z := mini(ceili((center.z + maxf(half.z, cell_size * 1.05) - origin.y) / cell_size), size.y - 2)
	if last_x < first_x or last_z < first_z:
		return
	present[id] = true
	# The water it is in, in each column: that of the space its lower part is in.
	var probe := bounds.position.y + minf(0.3, half.y)
	# Far from any water (most of the time): nothing to do.
	if not _body_depths.has(id) or _body_depths[id] <= 0.0:
		var wet := false
		for column: int in [first_z * size.x + first_x, first_z * size.x + last_x, last_z * size.x + first_x, last_z * size.x + last_x, roundi((center.z - origin.y) / cell_size) * size.x + roundi((center.x - origin.x) / cell_size)]:
			var c := _cell_near(column, probe)
			if c >= 0 and depth[c] > WET:
				wet = true
				break
		if not wet and last_x - first_x < 6 and last_z - first_z < 6:
			_body_depths[id] = 0.0
			_body_bottoms[id] = bounds.position.y
			_body_room.erase(id)
			return
	# The water around it: the highest surface just around it (under it, the water is lifted by the
	# room it takes itself), or else under it. A body narrower than a column takes its room in the
	# column and its four neighbours.
	var radius_x := maxf(half.x, cell_size * 1.05)
	var radius_z := maxf(half.z, cell_size * 1.05)
	var level := -INF
	var under := -INF
	for z in range(maxi(first_z - 1, 1), mini(last_z + 1, size.y - 2) + 1):
		var dz := (origin.y + z * cell_size - center.z) / radius_z
		for x in range(maxi(first_x - 1, 1), mini(last_x + 1, size.x - 2) + 1):
			var c := _cell_near(z * size.x + x, probe)
			if c < 0 or depth[c] <= WET:
				continue
			var dx := (origin.x + x * cell_size - center.x) / radius_x
			if dx * dx + dz * dz >= 1.0:
				level = maxf(level, minf(ground[c] + obstacle[c] + depth[c], ceiling[c]))
			else:
				under = maxf(under, minf(ground[c] + depth[c], ceiling[c]))
	if level == -INF:
		level = under
	var bottom := bounds.position.y
	var submerged := maxf(level - bottom, 0.0) if level > -INF else 0.0
	var deepest: float = _body_depths.get(id, 0.0)
	# Magic moves some bodies without giving them a velocity (a chunk bursting out of the ground):
	# their speed is how far they moved.
	if _body_bottoms.has(id):
		var moved := (bottom - float(_body_bottoms[id])) / dt
		if absf(moved) > absf(velocity.y):
			velocity.y = moved
	_body_bottoms[id] = bottom
	if submerged > 0.0:
		if deepest <= 0.0 and velocity.y < -SPLASH_SPEED:
			splashed.emit(Vector3(center.x, level, center.z), {"speed": -velocity.y, "mass": mass, "radius": maxf(half.x, half.z), "volume": volume})
		_body_depths[id] = maxf(deepest, submerged)
	else:
		if deepest > 0.05 and velocity.y > SPLASH_SPEED:
			splashed.emit(Vector3(center.x, bottom - 0.05, center.z), {"speed": velocity.y, "mass": mass, "radius": maxf(half.x, half.z), "volume": volume, "rising": true})
		_body_depths[id] = 0.0
		_body_room.erase(id)
		return
	# The room it takes in each column under it, so that what it pushes aside adds up to the part
	# of it under the water.
	var cells := PackedInt32Array()
	var heights := PackedFloat32Array()
	var displaced := 0.0
	for z in range(first_z, last_z + 1):
		var dz := (origin.y + z * cell_size - center.z) / radius_z
		for x in range(first_x, last_x + 1):
			var dx := (origin.x + x * cell_size - center.x) / radius_x
			var reach := dx * dx + dz * dz
			if reach >= 1.0:
				continue
			var c := _cell_near(z * size.x + x, probe)
			if c < 0:
				continue
			var low := bottom
			var high := bounds.end.y
			if not upright:
				var chord := half.y * sqrt(1.0 - reach)
				low = center.y - chord
				high = center.y + chord
			var height := minf(high, level) - maxf(low, ground[c])
			if height <= 0.0:
				continue
			cells.append(c)
			heights.append(height)
			displaced += height * _area
	if displaced <= 0.0:
		_body_room.erase(id)
		return
	# Scale to the body's real volume under the water (rocks aren't ellipsoids).
	var underwater_share := clampf(submerged / maxf(bounds.size.y, 0.01), 0.0, 1.0)
	var wanted := volume * underwater_share
	var scale := clampf(wanted / displaced, 0.15, 1.5)
	for k in cells.size():
		heights[k] *= scale
		taken[cells[k]] = taken.get(cells[k], 0.0) + heights[k]
	_body_room[id] = [cells, heights]

#endregion
