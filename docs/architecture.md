# Architecture

How the code is organised and why. It covers what exists after Milestone 1, Stage 2, the
terrain step that made the whole arena out of matter, big rocks (cutting rock that sticks out
of the ground free and lifting it whole, limited by mastery), water (lying on the terrain,
flowing, and ready to be bent), movement (the motor that chains dashes, walls, ledges,
glides and slams), and matter breaking under blows (rocks cracking, splitting and shattering,
craters in the ground, columns snapping). The long-term design is in
[`game_design.md`](game_design.md).

## Three layers

```
 Input                        Game logic                              Presentation
 ─────                        ──────────                              ────────────
 PlayerInput ──┐                                                    ┌─ CharacterVisual / TrainingDummyVisual
 (keys, mouse, │  CharacterIntent   GameCharacter ── MagicSystem    │  CameraRig, TargetMarker
  camera)      ├────────────────▶  (movement,       (abilities,  ───┤  Hud, HealthBar3D
 TrainingDummy-│  plain data,       health, hits)    resources)     │  Vfx (dust, chips, damage numbers)
 Controller    │  every tick              │                         │
 (later: AI,  ─┘                          ▼                         │  reads state, listens to signals and
  network)                 World ── PhysicalObject (Rock) ── Hit ───┘  World.effect_requested; never
                           (spawning, limits, reset, events)            changes game state
```

- **Input → intent.** A `CharacterController` fills a `CharacterIntent` each physics tick: move
  direction, dash (pressed) and sprint (held), jump, slam, the aim ray, and logical magic buttons
  (`primary`, `secondary`) plus an `adjust` axis (the mouse wheel), and `turning`/`turn` (holding the turn
  key, the mouse and wheel turn the held object instead of the view: `Ability.can_turn_held()` says when
  there is one, and `PhysicalObject.turn_held()` keeps it in the orientation it is given). `PlayerInput` is the only code that reads the keyboard and
  mouse, and `GameActions.INTENT_BUTTON_ACTIONS` is the one place where logical buttons meet real
  Input Map actions. The training dummy, future AI or a network peer are just other controllers.
- **Game logic** never reads input devices or depends on visuals. `GameCharacter` has its
  `CharacterMotor` move it from the intent, then ticks its `MagicSystem`. This split is the main preparation for
  multiplayer: intents could be sent over the network and the simulation run from them.
  No networking is built.
- **Presentation** only reads state and reacts to signals (`damaged`, `landed`...) and to the
  World's `effect_requested` channel (`&"impact"`, `&"rock_extracted"`...). Deleting `Vfx`, `Sfx`
  or `TargetMarker` changes nothing in the game. `Sfx` plays placeholder sounds synthesised in code
  (for now the boom of a chunk torn out or a rock cut free, and the rumble of a strain); the other
  sound hooks will plug into the same channel in Stage 3. An effort that lasts (cutting a rock
  free, lifting a heavy one) is announced by `&"strain_started"` (with its mass, duration and where
  it is cut), `&"strain_changed"` and `&"strain_ended"`, tagged with who strains, so the dust, the
  rumble and the camera tremble can follow it without polling the ability.

## Movement

```
CharacterIntent ──▶ CharacterMotor ──velocity, move_and_slide──▶ GameCharacter (the body)
 move, dash, sprint,   one mode at a time:                        announce(kind) ─▶ movement_event (signal)
 jump, slam            NORMAL · DASH · WALL · MANTLE · SLAM                       └▶ World.effect_requested
                             ▲
                   MovementDefinition (data: player.tres): every speed, time and cost, which moves exist
```

- **`CharacterMotor`** (`src/characters/movement/`) is everything about how a character gets around.
  `GameCharacter` keeps what a fighter is (health, hits, knockback, stagger, water, facing) and calls
  `motor.tick()` once per physics tick. The motor is in one **mode** at a time: `NORMAL` (running,
  sprinting, jumping, falling, gliding, wading, swimming, staggered), `DASH`, `WALL`, `MANTLE`
  (climbing over a ledge) or `SLAM`. Each mode sets the velocity for the tick; the motor then moves
  the body and looks at what happened (landed, reached the ground, the ledge is passed).
- **Moves chain.** A mode's tick first checks what can take over from it (a dash from a run, a jump
  or a slam out of a dash, a wall or a ledge met while dashing or airborne), and the new mode runs
  in the same tick, so nothing waits a frame. Each move hands its speed to the next: a dash ends at
  sprint speed, a jump out of it keeps most of it, speed above what is wished bleeds off slowly
  instead of being cut, and climbing over a ledge resumes at the pace it arrived with.
- **Steering, not braking.** On the ground and in the air the direction of travel turns towards the
  wished one at a rate (fast at a run, slower at a sprint) while the speed is brought to its target
  separately. That is what lets a sprint carve an arc at full speed.
- **Walls and ledges are found, not marked.** Nothing in the arena says "climbable": the motor
  casts a few rays at the terrain (which changes all the time). A wall is a surface too steep to
  stand on in front of the body; a ledge is where that wall ends within reach, level enough to stand
  on, with room for the body.
- **Free movement while climbing.** `CharacterBody3D`'s own rules for floors and walls are made
  for walking, and stop the body dead where a wall bends. In `WALL` and `MANTLE` the body is
  switched to its floating motion mode (plain sliding), and back when the move ends; the motor then
  finds the ground with a ray instead of `is_on_floor()`.
- **Stamina** belongs to the motor (it is the movement's resource, as energy is the magic's): dashes,
  getting onto and staying on walls, and gliding spend it; it comes back on the ground.
- **Data-driven.** A `MovementDefinition` resource holds every value and a switch per move, so a
  character's movement set is an Inspector edit: the dummy's has no dash, walls, glide or slam.
  Later, a kind of magic could bring its own set (an air bender that glides for free, an earth
  bender that doesn't).
- **Telling presentation.** The motor calls `GameCharacter.announce(kind, details)` for what is
  worth showing (`&"dash"`, `&"air_jump"`, `&"mantle"`, `&"glide_started"`, `&"slam_landed"`, `&"hard_landing"`, `&"dodged"`, `&"stamina_refused"`...). It
  goes out twice: as the character's `movement_event` signal (the body's poses, the HUD's stamina
  flash) and on the World's effect channel tagged with who moved (dust, sounds, camera shake).
  `CharacterVisual` and `CameraRig` otherwise just read the motor's state (its mode, whether it
  glides or sprints, how far through a climb it is).
- **Bending on the move.** Magic is ticked after the motor in every mode, so abilities work in the
  air, in a dash and over a ledge. The body faces where the move takes it (`get_facing_override()`:
  a dash, a ledge, a sprint) and otherwise where it aims.

### Room for fighting hand to hand and with weapons

Not built, but the controls and the motor were laid out for it:

- **The dash is already the dodge.** `CharacterMotor.is_dodging()` is true for the first moments
  of a dash, `GameCharacter.receive_hit()` lets hits through then and emits `dodged(hit)`: the hook
  for a counter-attack or a slowed moment after a close dodge.
- **The two mouse buttons are "the two hands".** Abilities read the logical buttons `primary` and
  `secondary` from the intent, never the mouse. A sword or bare hands would be another thing that
  reads them (a light attack and a heavy one or a guard), chosen by a stance or by what is
  equipped, with the same hints and HUD. Q, E, F, the middle button and the number keys are free
  for a stance switch, a lock-on and skills.
- **An attack would be one more motor mode.** A strike that carries the body forward, can be
  cancelled by a dash and can't be walked out of is exactly what `DASH` and `SLAM` already are: a
  mode that sets the velocity for a while, with rules for what may take over from it.
- **The slam is the plunging attack.** Its shockwave already delivers a `Hit` (tagged `&"slam"`)
  with damage and knockback from the height fallen; a weapon would change its numbers, not its
  plumbing.
- **Hits are generic.** A blade or a fist delivers the same `Hit` as a rock, so knockback, stagger,
  the dodge and the damage numbers work unchanged.

## Magic

```
MagicSystem (abstract)            ElementalMagic                     ElementDefinition (data: earth.tres,
  tick(intent) / cancel_all()  ◀──  energy that regenerates    ◀────   water.tres): name, colour,
  can_pay() / pay(), mastery        elements[], one in hand,           abilities[]
  HUD / marker / camera /           switched with Tab                        │
  animation queries                                                          ▼
                                                              AbilityDefinition (data: rock_manipulation.tres,
Ability (abstract, runtime, one per caster)  ◀─ create_ability() ─  water_bending.tres): trigger button
  tick(intent) / cancel() / hint / target preview / focus point      + all tuning values
    ├── RockManipulationAbility
    └── WaterBendingAbility ──▶ WaterControl (the control field holding a LiquidBody)
```

- **`MagicSystem`** is the contract every kind of magic follows. It knows nothing about elements
  or energy. It runs once per tick after the character moves, spends its own resource through
  `can_pay()` / `pay()`, and answers generic questions so the HUD, target marker, camera and body
  animation can present any kind of magic: resource bars, abilities with their buttons, hint
  text, a status line, target preview, charge progress, the object being held (the camera steps
  back for big ones) and where the hands should reach.
- **Mastery** (`MagicSystem.mastery`, 1 to 4) is how skilled the wielder is with their magic.
  Every kind of magic has one; each ability decides what it changes. For earth, the
  `RockManipulationDefinition` turns it into the heaviest rock that can be lifted, what is lifted
  at once, how long heavier rock takes and what holding it drains. There is no progression yet: it
  is set on the `Magic` node, and M (a testing aid in `Main`) cycles it.
- **Elemental magic is one category, not the base.** `ElementalMagic` adds what is specific to
  bending: one element at a time (an `ElementDefinition`) and a regenerating energy pool. A future
  non-elemental system (runes with charges, summons with cooldowns...) subclasses `MagicSystem`
  directly. It can have its own resources, activation rules and targeting, and still use the same
  characters, objects, `Hit`s and arena.
- **Switching elements.** `ElementalMagic.elements` lists the elements a wielder can switch between
  (the player has earth and water). `CharacterIntent.switch_element_pressed` (Tab) cancels what the
  element in hand was doing (a held rock is dropped, held water let go) and hands over to the next.
  Each element's abilities are made once and kept, so switching back finds them as they were. Energy
  and mastery are shared. `MagicSystem.abilities_changed` tells the HUD to list the abilities again,
  and `get_switch_hint()` gives it the "Tab Water" label.
- **Data-driven abilities.** `AbilityDefinition` resources hold the data (name, trigger button,
  every tuning value) and create the runtime `Ability` for each caster. Tuning or making a variant
  (say, a heavier "boulder" version) is an Inspector edit on a `.tres` file. A new element is a new
  `ElementDefinition` plus its abilities: for example, `fire.tres` listing a fireball definition,
  assigned to a character's `Magic` node.
- **Abilities are input-agnostic.** They read logical buttons from the intent. Their hint texts
  use `{primary}` / `{secondary}` / `{adjust}` placeholders, which the HUD replaces with the keys
  actually bound. The training dummy bends this way: `TrainingDummyController` (its attacks are
  a pause-menu setting) presses `switch_element`, `primary`, `secondary` and `wave` on its own
  `ElementalMagic` (earth with bigger chunks, `earth_dummy.tres`, and water), so its throws cost
  energy, can be caught and land as matter like the player's. A few small hooks let an AI drive
  an ability without a crosshair: `MagicSystem.dormant` (not ticked while it stands still),
  `CharacterIntent.aim_exact` (throw at `aim_point` itself, not along the view ray),
  `Ability.is_holding()` (raised and ready to throw) and `WaterBendingAbility.giant_override` (a
  large body of water for this caster, whatever the prototype key says).

## Terrain: the arena is matter

Nothing in the arena is a static prop. The floor, the cliffs around it, the platform, ramp, steps,
cover walls and columns are all one block of matter (`src/terrain/`), which earth magic can pull
out, dig into and break, and every change lasts until the arena is reset.

```
Arena (layout) ──fills──▶ VoxelGrid ◀──reads/writes── VoxelTerrain ──▶ chunks: mesh + collision
                          density + material              │  extract(TerrainCarve) ─▶ TerrainPiece ─▶ Rock
                          per point (1/3 m)               │  piece_detached ─▶ World ─▶ Rock (falls)
                                                          │  deposit(TerrainPiece) ◀─ World (rock settles)
                                                          └─ SurfaceNets turns grid ranges into meshes
```

- **`VoxelGrid`**: points every 1/3 m, each holding a *density* (signed distance to the surface,
  positive inside matter) and a *material* (`TerrainMaterials`: soil, stone, cut stone, cliff rock,
  bedrock, each with a colour and a mass per m³). Because density is a distance and not just
  full/empty, surfaces lie between points: the world is shaped like rock, not like blocks, while
  still being "made of cells" like Minecraft. `solid_fraction()` turns a point's density into how
  much of its cell is filled; every volume and mass is measured that way, so what leaves the ground
  and what arrives elsewhere always adds up.
- **`SurfaceNets`**: turns a range of the grid into a flat-shaded mesh (one vertex per cell the
  surface crosses, one quad per grid edge it crosses). A cell's vertex goes where the surface's
  faces meet inside it (dual contouring): every edge crossing gives a point and the way the
  surface faces there, read from the density (a signed distance), and the vertex is the point
  closest to those planes. So the rim and corners of a pit, a wall or a step stay sharp instead
  of being cut off by a cell, whichever way they are turned. Near an edge of the surface a grid
  point holds its distance to the nearer face, which would skew the crossings and their facing:
  the mesher spots this (estimates that disagree, a distance that stops growing) and relies on
  the side that measures the right face. Cells where the density is linear (flat ground, plain
  walls) skip all this, and nearly parallel planes (gentle curves, rough cliffs) leave the
  vertex at the average of the crossings. Each face is coloured by its material and carries its
  original world position in its UVs, so floor markings and stone grain stay on a chunk after
  it has been pulled out.
- **`VoxelTerrain`**: owns the grid and draws and collides it as 8 m chunks (24 cells), rebuilt
  when they change (the chunk where the change happened at once, the others within a small
  per-frame budget). It is the only thing that changes the grid:
  - `extract(carve)` removes a `TerrainCarve` region and returns what was really there as a
    `TerrainPiece`: its shape sampled finely, its mesh and convex hull, and its volume and mass as
    measured from the grid. The hole and the piece match. A carve is set against the surface and
    comes in two shapes: `BLOCK`, a squared-off block cut straight in (what the rock ability pulls
    by default, chosen by `RockManipulationDefinition.chunk_shape`), and `LUMP`, a lumpy ball sunk
    into the surface that leaves a bowl, kept for abilities that scoop matter out. A carve changes
    points up to one grid spacing outside its region (the surface lies between points), so those
    are visited too.
  - After every removal it checks that the matter around the cut is still connected to bedrock or
    the edge of the map (a downward-first flood fill with a size cap). Anything that isn't breaks
    off as a piece (`piece_detached`): cut a column's base and the whole column falls.
  - `deposit(piece, transform)` puts a piece back into the grid where its rock lies, only if the
    result joins held-up ground.
  - `find_outcrop(point, normal, max_mass)` finds the piece sticking out of the ground at an aimed
    point that could be taken whole, as a `TerrainOutcrop` (its grid points, mass, the level of the
    cut, bounds). It goes down from the aimed point a grid level at a time, taking in everything
    connected above that level, and stops at the first level that adds far more than the levels
    above (the piece widens into the floor, or joins the cliff or the platform it stands on) or
    that reaches too far (20 m, or beyond the mass it was asked about): that is where it meets the
    ground. The walk runs in straight lines first, so flat ground and the cliffs are given up on
    in a fraction of a millisecond. `recut_outcrop()` moves the cut up or down, `outcrop_mesh()`
    draws it for markers, and `sever()` takes it out as a `TerrainPiece` standing where it stood,
    leaving a flat cut. An outcrop describes the terrain as it was (`version`); once the terrain
    changes it is looked up again. The flood fill that breaks loose matter off shares the code
    that turns a group of grid points into a piece.
  - Bedrock (below `Arena.BEDROCK_HEIGHT`) is never removed: digging stops there.
  - `reset()` restores the original grid.
- **Pieces become rocks.** `Rock.build_from_piece()` makes a `PhysicalObject` from a
  `TerrainPiece`: same mesh, the piece's mass, and its collision shapes. The rock remembers its
  piece so it can settle back into the ground later.
- **Hollow rocks collide as convex parts.** A moving body can't collide as its triangle mesh
  (Jolt doesn't collide two meshes, and the terrain is one), so a rock is a convex hull, which
  closes over any hollow. When building a piece's mesh, `ConvexParts.split()` checks the piece's
  grid along x, y and z, and along the diagonals across each pair of them, for empty points with
  matter on both sides (inside the hull). Connected, they form a gap. The diagonals are what see
  the inside corner of an L or a step, which no line along an axis crosses from matter to matter. A gap counts if something could get into it, however big the rock: at least
  0.3 m across every way, 0.05 m³, and filling a quarter of its box (not a thin crack). All the
  gaps of a region are cut around at once, in layers along one axis: the matter under them, the
  matter over them, rectangles filling the layer around their footprints, and in each gap's own
  column its floor and the wedges of matter beside it (a pit turned against the grid leaves one in
  each corner of its footprint; each convex group of them is a part). The axis chosen is the one
  where no two gaps share a column, then the one with the fewest parts. Gaps found in a region go
  with the pieces cut from it, since a gap at a piece's edge would not be found again there. Each
  part is checked again, up to 64 parts, past which the smallest gaps stay filled. The cistern is
  5 parts, an L 3. The platform cut free with ten pits dug in it, turned every way, is about 55
  (two inside corners of its outline among them), split in about 20 ms (headless) of the 240 ms it
  takes to cut free. A quick look on every third line comes first, for the whole piece and again
  for each part cut from it: it adds up the empty runs at least 0.3 m long near each place (in
  windows 1.2 m across), and only where they could make a gap does the full test run. The result is kept in
  `TerrainPiece.parts`, and the rock gets one `CollisionShape3D` per part. A part's hull is made of
  the mesh vertices of the cells touching its matter (plus its box's corners where they are
  matter), so neighbouring parts overlap along their seam and none reaches across a gap. Almost
  all matter is a solid lump that keeps its one hull (`parts` empty). A quick look first reads
  every third grid line, counting only runs of empty points as long as a gap is wide, so that
  look is all a solid lump costs. Parts also give hollow rocks a truer centre of mass: Jolt takes
  it from the shapes. A rock resting asleep costs nothing however many parts it has. Tumbling,
  the pitted platform measured the same frame times as its one hull.
- **Resting rocks sleep.** Jolt puts a still body to sleep, after which it costs nothing. But
  setting a body's velocity or spin from `_integrate_forces()`, even to zero, wakes it. So code
  there writes only when it changes something real: rolling resistance leaves spin under
  `Rock.STILL_SPIN` alone, and floating in water skips a body lying still on the bottom.
- **Matter is conserved.** Pulling a chunk moves matter from the grid into a rock; a collapse and
  a rock cut free do the same; when there are too many rocks, `World` settles the oldest one lying
  still back into the grid where it lies, instead of deleting it. Only crumbs smaller than 15
  litres turn to dust.
- **Targeting reads the terrain.** Abilities ask `VoxelTerrain` what is at a point
  (`material_at()`), how much a region holds (`measure()`), what sticks out there
  (`find_outcrop()`), and take it (`extract()`, `sever()`). A future ability that raises walls or
  pillars would add matter with the same grid operations.
- **Natural outcrops.** Besides the built features, `Arena._add_outcrops()` places rock that looks
  loose but is joined to the ground: a half-sunk boulder, a big tor, a leaning spire and a slab on
  edge, each a different weight so every mastery level has something to lift.

## Water: lying on the terrain, ready to be bent

Water is matter too, and its amount is kept exactly: it is never created or destroyed by accident,
only moved.

```
VoxelTerrain ──changed(box)──▶ WaterField ◀── bodies (World): rocks, characters ──▶ splashed ─▶ World ─▶ Vfx / Sfx
 (ground under the water)      depth per column (1/3 m)                                    effect "water_splash"
                               flow per pipe, tiles that sleep ──stepped(tiles)──▶ WaterSurface (texture, tiles)
                               take() ─▶ LiquidBody (parcels; Liquids) ─each parcel lands─▶ add()
```

- **`WaterField`** is a height field over the arena: one column per terrain grid column, each with
  the height of the ground under the water and the depth of the water on it. Between neighbouring
  columns, water flows through "pipes" that speed up while one surface is higher than the other and
  keep their momentum (the virtual-pipes shallow-water model): it runs downhill, sloshes and makes
  waves. Water only ever moves from a column to its neighbour, and never more than a column holds, so
  the total stays exactly the same (it is stored in double precision, and the smoke test checks it to
  a millionth of a cubic metre).
- **Cheap at rest.** The columns are grouped in tiles of 16 x 16; a tile whose water has come to rest
  sleeps and costs nothing. Anything that disturbs it wakes it: water added or taken, the ground
  changing under it, a body moving in it, or a neighbour whose surface differs from its own by more
  than a few millimetres (a larger difference than tiles are left with when they fall asleep, so
  neighbours don't keep waking each other) and from which water would cross fast enough to count as
  moving (so a thin film trickling down a bank, which let the tiles around it sleep, doesn't wake them
  again). While water runs fast somewhere it is simulated 60 times a second (longer steps would make
  fast water tremble); otherwise 30 times a second. The bed holds water back the more the faster and
  shallower it runs (Chézy drag), so a sheet rushing down a slope is slowed while a puddle still levels
  out. Small ripples on deep water are damped hard once a tile is almost still, and only the edge of
  spilt water clings (it stops as a puddle about a centimetre deep instead of spreading forever, and
  more water poured in pushes the edge further out): so a disturbed pond goes back to sleep within
  seconds.
- **Falls.** Where the ground drops by more than 0.2 m from one column to the next and the water
  below is lower than the ledge, the water falls off it: its pipe pours at the rate of a weir,
  √(g h) × h per metre of edge for water h deep on the ledge, whatever lies below. So the water stays
  deep right up to the edge (a deep drop below no longer sucks the last column down into a steep
  slope), and the flow over the edge doesn't depend on the drop's height. The tile wake check measures
  a fall the same way. It costs one comparison per pipe.
- **It follows the terrain.** `VoxelTerrain` announces every change (`changed`); the water reads the
  columns there again on its next step and wakes. Removing ground under water lowers its surface (it
  flows in from around: dig beside the pond and the pond drains into the hole); adding ground under it
  raises it (it flows away).
- **Water at several heights.** A column's water open to the sky is its main cell, the one the grid
  of pipes joins. Each enclosed space in the column (found as the gaps between its runs of matter, at
  least 0.12 m high: a tunnel, a cave, a hole through a wall, the space under an overhang) is a cell
  of its own, with a floor and a ceiling, so water can lie in a tunnel under the pond. Wherever the
  spaces of two neighbouring columns meet, a link joins their cells and carries water like a pipe,
  through the opening between them (its sill and top) and at least as deep as over a weir; over a sill
  high above the water beyond, it pours at the weir rate. A full enclosed cell holds its water under
  pressure (a Preissmann slot: as if a narrow slot, 5% of the column, rose from its ceiling), so the
  pond pushing into a flooded tunnel lifts the water up a shaft at its other end to the pond's level;
  a cell about to fill is kept from overshooting the head pushing into it, while water running
  through a full cell isn't held back. Links are stepped by the tiles of their columns after the grid
  passes (they leave the grid's own loops unchanged), and woken across tiles like pipes. When the
  ground changes, a column's water stays on the floor it was on or falls onto the floor under it;
  where its space was filled in it is pushed up into the space above. The arena starts with about
  680 enclosed cells and 1,350 links, nearly all under the cliffs' overhangs; dry links cost nothing.
  `level_at()`, `depth_at()`, `take()`, `add()` and the bodies in the water use the space at the
  point's height (`cell_at()`: the space it is in, or the one above if it is inside the ground, but
  not more than 1 m above), so the rock beside a dry tunnel isn't in the pond over it.
- **Bodies in it.** Every physics tick, the field looks at the rocks and characters in the water.
  Each takes room in the water columns under it (as much as the part of it under the surface), which
  raises the water around it and makes waves as it moves; a resting rock keeps its room without being
  measured again. Falling in fast or bursting out makes a `splashed` signal, which `World` passes on
  as a `water_splash` effect. `PhysicalObject` reads the surface around itself to be held up by the
  water it displaces and slowed down (water is 40 kg/m³ on the game's scale, about 40% of rock, as in
  reality). A character wades (slower the deeper it is) and swims with its head out where it is
  too deep to stand (the motor's `NORMAL` mode; no dashing or climbing while swimming); `CameraRig` stays above the surface.
- **Ready to be bent.** `take()` removes water from the columns around a point (a dip that refills,
  waves); a body of water in the air (`LiquidBody`, below) carries it, weighing what its water
  weighs, and gives it back with `add()` where each of its parcels lands: into a pond, down a slope
  or as a puddle. Water landing with a velocity (parcels, drops) passes on a share
  (`LANDING_PUSH`) of its horizontal momentum: `add()` adds it to the flows of the pipes around
  the landing (capped at `MAX_SPEED`, the tiles across them woken), so a slug thrown along the pond
  drives a wave ahead of it and a pour sets the water running its way. Only flows change, so the
  volume stays exact. `World.total_water_volume()` (the field, the bodies and drops in the air and the
  water held in rocks) never changes. `intersect_ray()` finds where an aim meets the water's
  surface, for water magic to target it.
- **Bodies of water in the air (`LiquidBody`).** Water in the air is a small cloud of parcels: 4 to
  32 points, each carrying a share of the water, held together like a liquid (a stripped-down
  position-based fluid, GDScript only). Each pair of parcels near each other is pushed apart closer
  than a rest distance (pressure, never faster than 1.5 m/s, so a heap oozes apart rather than
  bursting), pulled together beyond it (cohesion, strongest halfway to a break distance and weaker
  past that, so the most stretched link gives way first: a neck), and their velocities are evened
  out a little (viscosity). The air slows the parcels it reaches, those with few neighbours, so fast
  water loses its outside first. Every few frames a body splits into the groups of parcels still
  linked: a group becomes its own body, a lone small parcel a drop. Each parcel lands on its own: it
  samples the terrain's grid (with a clearance, so it samples again only once it may have reached
  matter), checks the water under it, and casts one ray per frame only while a box query finds a
  rock or character near its body. Landing, its water goes to a rock's hollow
  (`WaterPocket.catch_water()`) or `add()`, so a pour lands as a stream of small splashes. Parcels
  flying into a character hit it from the momentum of the parcels reaching it (`Hit`, as
  `PhysicalObject` does). A body is held through its own small API (`grab()`, `set_control()`,
  `release()`, which throws its front a little faster than its back so it draws out). A new body's
  parcels are close-packed (every neighbour at the rest distance), so it starts round and at rest.
  `Liquids` (one node under `World`, `world.liquids`) owns the bodies: it steps them, merges those
  whose parcels touch, keeps all parcels within a budget (256: past it, the nearest parcels join),
  and does the landing (`deposit()`) and the effects. A rock's hollow pours into one body per pour
  (`feed()`): every 1/30 s a parcel leaves from each of up to four points along the low edge of its
  rim (fewer for a trickle), so a strong pour falls as a sheet. Cost: at a full budget about 0.5 to
  0.65 ms per physics frame in a window, most of it the pairs (worked out every other frame, the
  bodies taking turns).
- **Water bending: a control field, not a grip on a point.** `WaterBendingAbility` draws water out of
  the field where the aim meets it (`intersect_ray()`, `take()`), or from around a bender standing
  in it, into a `LiquidBody` that rises out of the surface, and holds it with a `WaterControl`: a
  form (a ball in front of the bender now; a ring, a whip and a wall later) that each parcel is
  pulled towards. The field's grip on a parcel (the most acceleration it gives it) is full at the
  water's middle and falls off with the square of the distance, to nothing at the control radius,
  past which water is let go of. It holds each parcel up first, as far as its grip beats gravity, and
  moves it with what is left (three times that, at most what the middle has left), so water held
  well moves as one. The grip comes from the control's strength: mastery, less with the load, less
  as energy runs low, and less when the water is asked to move much faster than it can (the control
  slips). The form leads the water by at most 0.6 m, so far water is drawn in rather than dropped.
  So strong control holds a round ball (cohesion and pressure still shape it); weak control can't
  hold the edge up and the water sags, necks and drips; shaking it too fast makes the control slip
  and the edge flies off; the splitting `LiquidBody` already does makes those pieces free bodies,
  and the held one keeps its largest group. Holding drains energy per m³ per second. Throwing is
  `release()` with a launch velocity solved to the crosshair.
- **Water meeting water.** No two waters pass through each other, and every meeting keeps the total.
  Two bodies whose parcels touch first `collide()`: along the line they meet on, their parcels come
  to a common speed (momentum kept), the water nearest the meeting throws spray, and `Liquids.clash()`
  sends a `water_clash` effect sized by the smaller water and the closing speed (a sheet of spray
  across the line, mist, a slap; `Vfx._clash()`, `Sfx`). Then they merge, unless each is held by a
  different bender: those `repel()` (pushed apart, closing speed stopped) and each keeps its own.
  The big-water prototype does the same in `Liquids._meet_big()`: two `LiquidShell`s that touch
  `meet()` (knock together, a burst thrown up where they met), then `push_against()` each other when
  held by two benders, or one drains into the other (`merge_with()`: the held one takes, else the
  bigger). Two moving `WaterWave`s that touch: the one with more momentum takes the other's water
  over the next steps (`take_from()`, followed through `_wave_links`), the taken one stops being
  driven (both, if neither is twice the other), and a fast meeting throws up a crown of bodies and
  drops taken from the water there (`_wave_burst()`). Bodies flying into a shell go into it
  (`give_to()`); a body or shell landing in a wave lands in its water (`deposit(..., wave)`, checked
  before the ground under it, since a wave's water may be only a few centimetres deep). Rocks go
  through water and splash it (the existing hits on bodies and shells).
- **A wall of water stops what comes at it.** What is in a shell is told by its shape
  (`LiquidShell.contains()`): an ellipsoid, but a held wall is square-edged as it is drawn
  (`|x|^p + |y|^p + |z|^p < 1`, p = 2 / `WALL_SQUARENESS`), so its corners count. Water coming in is
  found by its whole move in a step, not where it ends (`entry()`: exact for an ellipsoid, in steps
  then narrowed down for the wall), so nothing fast slips through a wall 0.8 m thick: parcels
  (`LiquidBody.give_to()`, from `_prev` to `_pos`) and drops (`WaterDrops._into_shell()`, one
  `take_in()` per shell a step) alike. Only water already inside that is moving out through the
  surface (along `normal_at()`, not away from the middle: on a flat wall, water coming in low on a
  falling arc is moving away from the middle) is left alone, and what a shell throws out of itself
  (crowns, spray) doesn't go back in for `OUT_CLEAR`. Shells meet along their surfaces' normals
  where they touch (`contact()`), not the line between their middles, so a ball striking a wall off
  its middle is stopped as at its middle; while it drains into water held it is pressed onto its
  surface (`push_against()`, points moved out along the normal by `push_out()`) and strikes no one.
  A wave's water running into a held shell goes into it (`WaterWave.give_to()`, from `_meet_big()`):
  in each cell under it, the water above the shell's bottom there (`chord_at()`). The wall stands
  on what lies under it (`WaterBendingAbility._giant_hold_point()`: `WALL_SINK` into the ground),
  so all of a wave goes in; aiming up past `WALL_LIFT_DEAD_ZONE` lifts it, and what runs or flies
  lower then goes under it (a wall against what comes from above).
- **One smooth surface.** Each body is drawn as one surface (`liquid_body.gdshader`): a box around
  it whose pixels each follow their line of sight in (sphere tracing) through a smooth minimum of its
  parcels (metaballs), passed as a uniform array of up to 32. Parcels at their rest distance read as
  one surface, a stretched link as a thin neck, bodies touching flow into one; a fast parcel is a
  capsule along its motion (a pour's parcels, 1/30 s apart, meet). Each pixel first picks the few
  parcels its line of sight passes near and marches only through those (at most 28 steps); normals
  come from the surface's slope; the light is computed where the surface is (`LIGHT_VERTEX`), not on
  the box. No screen or depth texture is read and `DEPTH` is not written: something inside a body's
  box in front of the water can be drawn over by it. A body small on screen is drawn as one sphere
  per parcel (a MultiMesh), as are drops (`WaterDrops`, `water_drops.gdshader`): points that each
  fall with one ray per frame. GPU cost measured on an RTX 4080 laptop: about 0.4 to 0.6 ms more for
  a body filling the screen, 0.2 to 0.3 ms for eight bodies in view; a weaker GPU on the web will
  take several times that.
- **Drawn on the GPU.** `WaterSurface` keeps the field in a texture array, one 16×16 layer per tile
  and one float texel per column (floor height, depth, flow to +x, flow to +z), for the open water;
  enclosed water is drawn by one more `WaterSurface` per deck (the highest enclosed space of each
  column is deck 1, the next one down deck 2...), made when water first lies in it, darker (it
  reflects little sky), its texels the cells of that deck and, for columns without one, a wall at the
  level of the water beside it, so the water is drawn up to the rock and fades out inside it. After a step it
  writes and uploads only the layers of the tiles that changed: the GDScript only copies raw values,
  and the shader works out the rest. The tiles with water are flat grids of vertices that the water
  shader lifts to their surface, blending between two texture arrays so the water moves smoothly
  between steps (a layer written into one is copied into the other at the next redraw, or right away
  if no redraw comes). Next to the water, dry columns take the water's height, so the surface
  reaches under the bank and the bank cuts it: the shoreline follows the real ground. The shader
  turns depth into colour and clarity and the shoreline into a fade, and adds ripples, a sky
  reflection and the sun's glint, and foam where the water runs fast or pours down a slope. Where the
  water falls off a ledge, the shader finds it from the columns it reads (the same rule as the
  field's): the lip's vertices move out to the edge of their column, nothing is smoothed across the
  ledge, and the steep face down to the water below is drawn as a sheet of white water whose streaks
  run down it, foaming where it lands (no CPU cost). Where the
  water runs, the ripples and foam drift with its velocity (from the flows), as two copies of the
  pattern half a cycle apart (a flow map); still water draws one copy that doesn't drift. Where
  something lands in the water (`WaterField.splashed`, `Liquids.landed`), rings spread: up to eight
  at once, as shader uniforms, with landings close in place and time merged into one (a pour). They
  only bend the light; the field makes the real waves. No screen or depth texture is read, so it
  looks the same on the web.
- **Water held in rocks.** A rock whose hollow holds water (the cistern cut free with its water, a
  bowl water was poured or thrown into) has a `WaterPocket` child; other rocks have none, and an
  empty hollow gets one only when water lands in it. Its water is a small height field of its own
  fixed to the rock (`TankWater`): columns about 0.2 m wide along the rock's up as it was made, a
  ring of walls round them, each column's floor the lowest of the hollow there and its open share
  how much of it isn't stone (a column along a wall is partly stone). Columns under an overhang (a
  roof over the water) are taken as wall: a height field can't hold water under a roof. It steps with
  the same kernel as the big-water wave (`ShallowWater`: outflow never more than a column holds,
  upwind transfer), feeling gravity less a share of the rock's acceleration (`WaterPocket.FEEL`:
  magic swings rocks about far harder than hands would, and at full acceleration a carried tank
  would spill at every move). The pocket's `volume` is the authority: after every step the columns
  are scaled back to hold it exactly (`fit_to()`). Water standing over a wall's top pours over it at
  the weir rate (`spill()`, from the walls' tops found on the matter beside the columns), into a
  `LiquidBody` stream from the wall's outer edge: a hard swing slops a wave over, a calm carry
  doesn't. Tipped past 60° (on its side, upside down) the columns can't move as water: it is eased
  onto the plane that holds its volume through the lowest wall top, and what is over it pours out
  there; back under 50°, it moves again. Lying still in a still rock, it sleeps and isn't stepped; it
  wakes when the pull it feels changes, water lands in it, or a body moves in it. Bodies are found
  each step with one box query over the hollow, asleep or not: each takes room in the columns under
  it up to the resting surface (measured against the sloshing surface, room and level fed each
  other and never settled), changing at most 2 m/s so nothing bulldozes a wall of water; characters
  get `GameCharacter.feel_water()` every step (they wade and swim as in the pond), drag the water
  near them along and are pushed by its own running; bodies falling in fast splash, throwing drops
  of its water. `PhysicalObject` floats and is dragged in it (`water_round()`), `World.water_level_near()`
  lets the camera see it, and water bending aims at it and draws from it (`intersect_ray()`,
  `take()`). Sunk under the pond its water joins the field; settled back into the ground it is left
  in the hollow there; broken, the rock splashes it out. Drawn as its real surface
  (`held_water.gdshader`: the column grid's vertices lifted to their surface from small float
  textures, sharing ripples, rings and foam with the pond through `water_common.gdshaderinc`).
  Cost in a window for the cistern (240 columns): asleep, about 0.1 ms per frame for the checks;
  someone standing still in it, about 0.2 ms; sloshing, about 0.55 to 0.85 ms (peaks 1.5 ms) plus
  about 0.1 ms to upload its textures, for the 7 to 10 s it takes to fall asleep after a hard swing.
- **Limits.** Each enclosed space holds one body of water resting on its floor (no air trapped under
  water against a ceiling); a waterfall is a straight sheet from the edge down to the water a column
  away, not an arc, and water pouring out of a hole in a wall isn't drawn as falling (it is in another
  deck than the water below). A flooded tunnel at rest can be about a centimetre out of level from end
  to end (each link counts heads within 0.4 mm as level). Swimming in a flooded tunnel floats a
  character up to its ceiling.

## Breaking and deforming matter

Rocks break, and the ground dents, when things are smashed together. The rules don't know what
struck: a rock knocking into something is one source of blows, a blast another, and any later magic
(a fireball, a spike, a sword) uses the same entry points (`src/matter/`).

```
Rock (striker) ──knock──▶ Breakage ──share of the energy──▶ strike(rock)  ─▶ crack · dent · split · shatter
                          (World)                       └─▶ strike_ground ─▶ crater (+ rim) · snap an outcrop
any magic ──Impact / blast()──┘          │
                                         ▼ queued, BUDGET_MS per frame
                         Fracture (geometry on VoxelGrids)  ─▶ fragments (Rocks of kind "fragment")
                         VoxelTerrain.dent() · sever()      ─▶ craters, snapped columns
```

- **`Impact`** is a blow to matter: the energy the struck matter takes, where, which way, how wide
  and what struck. It is to matter what `Hit` is to a character.
- **`MatterMechanics`** is how matter stands up to blows: strength (J/kg a 1 m piece takes before
  it breaks), hardness (who takes more of a knock), crush strength (J/m³ to dent it), brittleness
  (how many pieces), roughness and grain (how its broken faces look). Each material's values are in
  `TerrainMaterials` (soil breaks and dents easily into a few clods; stone is strong and brittle;
  dressed stone splits square; cliff rock is the toughest; bedrock never breaks). A piece made of
  several gets their average. Ice, wood or a frozen wall later only need their own values.
- **`Breakage`** (a child of `World`, `world.breakage`) decides what a blow does:
  - *Sharing a knock.* A rock that strikes something reports the energy the knock spent (half the
    push between them times their closing speed, from the physics step's contact impulses; a rock
    lying on the ground and struck from above counts as pinned against it). Of the two, the one
    that gives more takes more of it, and the ground gives twice as much as a loose rock of the same
    matter. A soil clod thrown at stone takes most of the blow; a stone thrown at soil ground leaves
    most of it to the ground.
  - *A rock* compares its share per kilogram with its strength: its matter's, lower for bigger
    rocks (bigger flaws), times its own hidden flaws (`Rock.flaw`, 0.8 to 1.25), less the cracks of
    earlier blows (`Rock.wear`). A long rock struck across its length snaps far sooner (like a
    beam). From weakest to hardest the blow: does nothing; cracks it and, if it crushes enough to
    show, dents it where it was struck; splits it in two (across its length if it is long, along the
    blow if it is compact); shatters it into more pieces the harder the blow and the more brittle the
    rock, smaller where it was struck. A rock breaking under another hardly slows the striker.
  - *The ground's share* crushes a crater (deep in soil, shallow in stone, none in bedrock), unless
    the blow is hard enough to snap what stands out of the ground there (a column, a wall, a step, a
    spire, a boulder, found by `VoxelTerrain.find_outcrop()`): the part above where it was struck
    breaks off as a rock, thrown by the blow. Tall, thin things snap far sooner when struck from the
    side.
  - `blast(center, energy, radius)` is an explosion: every rock in reach takes the share of the
    energy its size catches and is thrown back, and the ground under it is cratered. It does nothing
    to characters (a blast's `Hit`s are the caller's to give).
- **`Fracture`** does the geometry, on any `VoxelGrid`, so a rock's piece and the terrain share it:
  - *Breaking* cuts a piece along the planes of a Voronoi diagram: each fragment is the matter
    nearer its seed than any other. Two seeds facing across a plane split it; more seeds, crowded
    where it was struck, shatter it; seeds on a lattice give dressed stone its square blocks. Every
    point of the piece goes to one fragment, so their masses add up to the rock's exactly, and the
    broken faces get a roughness that is the same on both sides, so the pieces fit back together.
    Fragments are sampled on the rock's own grid (only small ones on a finer one), and the dual
    contouring mesher turns the cut planes into crisp faces.
  - *Denting* (`press()`) pushes a surface in along the blow, a round bowl deepest in its middle,
    following the surface whatever way it faces, and piles what it pushed away in a low rim around
    it: the same volume, so no matter is lost. `VoxelTerrain.dent()` uses it for craters (bedrock
    never moves; anything left hanging breaks off), a rock's piece for dents through
    `press_loose()`. A rock's grid keeps only one point of air around its matter, and where matter
    reaches a grid's outermost points the mesh is left open (see-through), so `press_loose()` first
    grows the grid with air wherever the rim could reach that far (`VoxelGrid.expand()`), then
    drops the added layers the rim didn't use (`VoxelGrid.crop()`). Under a millisecond, even on
    the platform.
  - *No dent goes through a wall.* Before denting a rock, `Breakage` measures the struck matter
    along the blow (`Fracture.matter_under()`). The dent and its rim change nothing past that
    wall's far side (`press()`'s `max_along`), so a hollow's far wall is left alone. The dent
    leaves at least `WALL_SKIN` grid steps of the wall. A blow that would go deeper cracks the
    rock (dented only as deep as the wall allows). One that would go `BREAK_THROUGH` times too
    deep breaks it where it was struck: split, or shattered when it is far more.
- **Matter is kept.** Fragments are `Rock`s of kind `&"fragment"` with their own pieces: they can be
  grabbed, thrown, broken again and settle back into the ground. A rock held when it breaks leaves
  its holder holding its biggest piece (`PhysicalObject.successor`).
- **Cost.** A weak blow is dismissed after a few multiplications, and a rock's shape (its long axis)
  is read from its hull's corners, not its grid. The real work is queued and done a step at a time
  (plan the cuts, build one fragment, mesh it, swap; press a dent; crater the ground), within
  `BUDGET_MS` (4 ms) per physics frame; a shatter into 8 takes 2 to 3 frames in a window. Dust and
  sound are sent at once, so the pieces come out of the dust. Craters merge while they wait, and
  past World's limits at most one old rock settles into the ground per frame, so a burst of
  fragments never costs a burst of terrain rebuilds.
- **Presentation.** `&"rock_broke"` (`mode` split, shatter or snap), `&"rock_dented"` and
  `&"ground_dented"` events: chips and dust (more dust for soil), a crack for stone and a crumble for
  earth, a jolt of the camera for a nearby break and a shake of the ground for a big crater.

## Shared physical vocabulary

What lets abilities, objects and, later, different kinds of magic interact without pairwise rules:

- **`PhysicalObject`** (a `RigidBody3D`): anything magic can hold, move and throw. Rocks (chunks
  pulled out of the terrain and pieces that broke off it) now (bodies of water in the air are
  `LiquidBody`, with their own small holding API); ice
  and debris later. In water, a free one is held up by the water it displaces and slowed down.
  - *Holding:* the holder gives it a target point and it pushes itself there with a **limited
    force**, so heavy objects follow more slowly. Anyone can grab a free object, which is how a
    thrown rock can be caught or re-thrown. The rock ability gives big rock a force that grows
    more slowly than its mass (so a column still moves, heavily), holds it off to the side, and
    makes it cost energy every second.
  - *Impacts:* damage and knockback come from momentum (mass × closing speed), so heavier or
    faster objects hit harder. They are delivered as a `Hit`. What a rock's knock does to the rock
    itself and to what it struck is `Breakage`'s (see "Breaking and deforming matter").
  - *Lifetime:* objects can *emerge* from a surface before becoming physical, and *dissolve*.
    Some kinds disappear after resting a long time; rocks never do (see "Matter is conserved").
  - *Weight on characters (crushing):* a rock tells each character it presses on, every physics
    step, how hard: `GameCharacter.add_load(weight_kg, presser, point)`. Only what drives the rock
    into the character counts (its weight; for a held rock, the hold's push plus, as much as the
    hold pushes, its weight), so a knock stays a `Hit` and walking into a rock never counts. The
    character keeps the share that presses it against something (a `test_move` along the load
    finds the ground, a wall or another rock; pressed against nothing, it is only carried). The
    load is eased as a vector (in fast, 0.03 s; out slower, 0.12 s), so a rock touching both
    shoulders by turns (a crease between its convex parts) presses straight down. A load slanting
    more than 40° from straight into what it is pressed against squeezes it out sideways instead.
    **The body gives way:** its capsule is pressed shorter from the top (feet in place, down to
    as short as it is wide), so what lies on it comes down with it; it never holds a weight up at
    full height while it dies. From `pin_load` (200 kg) it is pinned: pressed down up to 30% of
    the way, it only crawls (`MovementDefinition.crawl_speed`), with no jumping, dashing, climbing
    or sprinting, unhurt. From `hurt_load` (1 t) it collapses, losing 33 to 100 health a second
    (in blows tagged `&"crush"` that a dodge doesn't let through), the height it has left going
    with the health it has left, so it is flat when it dies. From `crush_load` (3 t) it is
    flattened in 0.3 s, n times quicker under n times as much (25 t: a few steps, before a slab
    on a head can tip off). Freed, it straightens up as far as there is room above it.
    Crushed, it passes through what pressed on it in the last half second (collision
    exceptions: it shrinks faster than a rock falls, so the rock may not be touching it at that
    moment), so the weight comes down onto the ground. The exceptions are lifted only once it has respawned *and* its body is clear
    of the rock: Jolt moves a teleported kinematic body during the next step, and a rock it was
    inside of would be shoved down through the ground. Respawning where a rock now lies, it
    stands on top. A rock pressing on a character never falls asleep (it would stop reporting).
    New things that bear down on characters (cave-ins, walls, ice) call `add_load()` the same way.
  - *Plowing through characters (`Rock`):* to Jolt a character is infinitely heavy, so a rock
    that runs into one gets back the momentum an 80 kg body wouldn't have taken, and the character
    is pushed. A character standing on the ground can't be pushed down, only sideways: along a blow
    slanting by `flat` (its horizontal share) it weighs M / flat². A rock coming down square on a
    head is stopped (its weight then counts as load); one sliding off a shoulder shoves the
    character aside and keeps falling. Before this, a rock lying on a character got back its fall
    speed every step, kept shoving the character along under it and never settled. Whatever the
    rock gets back, it never leaves a step faster or spinning faster than it went in (plus what
    gravity gave it): a character never flings a rock about (one set spinning by a character it
    lay on broke when it landed). Characters never count as a blow for `Breakage` either.
- **`Hit`**: damage, impulse (kg·m/s), contact point, source and tags. Anything with
  `receive_hit()` can be hurt: characters now, walls in Stage 3. Receivers turn the impulse into
  motion with their own mass.
- **`Surface`** tags what static bodies are made of: the terrain's chunk bodies are extractable
  earth (the exact material at a point comes from the terrain).
- **`World`** owns the arena and its terrain, the characters and everything created during play.
  It spawns objects with **per-kind limits** (20 rocks, 30 fragments; water in the air is kept to a
  budget of parcels by `Liquids` instead). Beyond a limit, the oldest rock lying still settles back
  into the ground; failing that, the oldest object nobody holds dissolves. It turns pieces that break off the terrain into rocks, runs the arena reset and the
  presentation event channel.

## Rules followed

- Game logic doesn't read input or depend on presentation. Presentation never changes game state.
- Physics runs at 60 Hz with physics interpolation. Anything moved per rendered frame (camera,
  target marker, effects) has interpolation turned off.
- Collision layers are named in `PhysicsLayers` and in Project Settings: world (the terrain),
  characters, structures, objects, boundary (the invisible arena walls, standing on top of the
  cliffs; the crosshair passes through them).
- Matter is never created or destroyed by accident: every change to the terrain goes through
  `VoxelTerrain`, which measures what it removes or adds.
- Scenes stay small: scripts build their own parts, and the arena and bodies also build in the
  editor (`@tool`).
- Deliberately not built: networking, progression, customisation, multiple playable characters,
  and a general event bus (the World's channel is enough).
