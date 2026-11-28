# Architecture

How the code is organised and why. It covers what exists after Milestone 1, Stage 2, the
terrain step that made the whole arena out of matter, and big rocks (cutting rock that sticks out
of the ground free and lifting it whole, limited by mastery). The long-term design is in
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
  direction, run, jump, the aim ray, and logical magic buttons (`primary`, `secondary`) plus an
  `adjust` axis (the mouse wheel). `PlayerInput` is the only code that reads the keyboard and
  mouse, and `GameActions.INTENT_BUTTON_ACTIONS` is the one place where logical buttons meet real
  Input Map actions. The training dummy, future AI or a network peer are just other controllers.
- **Game logic** never reads input devices or depends on visuals. `GameCharacter` simulates
  movement from the intent, then ticks its `MagicSystem`. This split is the main preparation for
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

## Magic

```
MagicSystem (abstract)            ElementalMagic                     ElementDefinition (data: earth.tres)
  tick(intent) / cancel_all()  ◀──  energy that regenerates    ◀────   name, colour, abilities[]
  can_pay() / pay(), mastery        abilities from its element               │
  HUD / marker / camera / animation queries                                 ▼
                                                              AbilityDefinition (data: rock_manipulation.tres)
Ability (abstract, runtime, one per caster)  ◀─ create_ability() ─  trigger button + all tuning values
  tick(intent) / cancel() / hint / target preview / focus point
    └── RockManipulationAbility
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
- **Data-driven abilities.** `AbilityDefinition` resources hold the data (name, trigger button,
  every tuning value) and create the runtime `Ability` for each caster. Tuning or making a variant
  (say, a heavier "boulder" version) is an Inspector edit on a `.tres` file. A new element is a new
  `ElementDefinition` plus its abilities: for example, `fire.tres` listing a fireball definition,
  assigned to a character's `Magic` node.
- **Abilities are input-agnostic.** They read logical buttons from the intent. Their hint texts
  use `{primary}` / `{secondary}` / `{adjust}` placeholders, which the HUD replaces with the keys
  actually bound. The dummy's turret mode (Stage 3) will drive the same rock ability through an
  AI controller pressing `primary`.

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
  `TerrainPiece`: same mesh, convex hull, the piece's mass. The rock remembers its piece so it can
  settle back into the ground later.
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

## Shared physical vocabulary

What lets abilities, objects and, later, different kinds of magic interact without pairwise rules:

- **`PhysicalObject`** (a `RigidBody3D`): anything magic can hold, move and throw. Rocks (chunks
  pulled out of the terrain and pieces that broke off it) now; ice and debris later.
  - *Holding:* the holder gives it a target point and it pushes itself there with a **limited
    force**, so heavy objects follow more slowly. Anyone can grab a free object, which is how a
    thrown rock can be caught or re-thrown. The rock ability gives big rock a force that grows
    more slowly than its mass (so a column still moves, heavily), holds it off to the side, and
    makes it cost energy every second.
  - *Impacts:* damage and knockback come from momentum (mass × closing speed), so heavier or
    faster objects hit harder. They are delivered as a `Hit`.
  - *Lifetime:* objects can *emerge* from a surface before becoming physical, and *dissolve*.
    Some kinds disappear after resting a long time; rocks never do (see "Matter is conserved").
- **`Hit`**: damage, impulse (kg·m/s), contact point, source and tags. Anything with
  `receive_hit()` can be hurt: characters now, walls in Stage 3. Receivers turn the impulse into
  motion with their own mass.
- **`Surface`** tags what static bodies are made of: the terrain's chunk bodies are extractable
  earth (the exact material at a point comes from the terrain).
- **`World`** owns the arena and its terrain, the characters and everything created during play.
  It spawns objects with **per-kind limits** (20 rocks, 30 fragments). Beyond a limit, the oldest
  rock lying still settles back into the ground; failing that, the oldest object nobody holds
  dissolves. It turns pieces that break off the terrain into rocks, runs the arena reset and the
  presentation event channel.

## Rules followed

- Game logic doesn't read input or depend on presentation. Presentation never changes game state.
- Physics runs at 60 Hz with physics interpolation. Anything moved per rendered frame (camera,
  target marker, effects) has interpolation turned off.
- Collision layers are named in `PhysicsLayers` and in Project Settings: world (the terrain),
  characters, structures, objects, boundary (the invisible arena walls, which the crosshair passes
  through so the cliffs behind them can be targeted).
- Matter is never created or destroyed by accident: every change to the terrain goes through
  `VoxelTerrain`, which measures what it removes or adds.
- Scenes stay small: scripts build their own parts, and the arena and bodies also build in the
  editor (`@tool`).
- Deliberately not built: networking, progression, customisation, multiple playable characters,
  and a general event bus (the World's channel is enough).
