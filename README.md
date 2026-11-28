# Elemental Combat Game

A 3D elemental combat game made with **Godot 4.5.1** (GDScript, Compatibility renderer, runs on
desktop and in the browser). Players fight by physically manipulating elements: tearing chunks of
earth out of the ground, holding them, moving them and launching them.

The arena is made of matter, not props: the floor, the cliffs, the platform, the columns, everything
solid can be dug into, pulled apart and broken, and every change stays until the arena is reset. Rock
that sticks out of the ground (a column, a boulder, a step) can be cut free whole and lifted, as far as
the earth bender's mastery allows.

Water lies on that terrain and follows it: a pond, a stone cistern above a dry channel, a rock pool.
It flows downhill, makes waves, pours into the holes you dig and out of the walls you break, and its
amount never changes. It is built to be bent: water can be taken out as a mass that carries its
volume and splashes back where it lands (the waterbender comes next).

- Long-term vision: [`docs/game_design.md`](docs/game_design.md)
- Current milestone brief: [`docs/milestone_1.md`](docs/milestone_1.md)
- How the code is organised and why: [`docs/architecture.md`](docs/architecture.md)

## Status

**Milestone 1 (earth combat prototype), Stage 2 of 3 done, plus the terrain step, big rocks and water.**

| Stage | Content | State |
| --- | --- | --- |
| 1. Foundation | Project setup, arena, third-person controller, camera, reset key | Done |
| 2. First ability | Magic and ability system, rock extraction and manipulation, training dummy | Done |
| Terrain | The whole arena is matter: real holes, digging down to bedrock, chunks from any surface, collapse, nothing vanishes | Done |
| Big rocks | Cut rock that sticks out of the ground free and lift it whole; charge time, weight limit and energy drain set by mastery | Done |
| Water | Water lying on the terrain (pond, cistern, rock pool) that flows, makes waves and splashes, follows the terrain as it is dug, lets you wade and swim, and never gains or loses a drop; ready to be bent | Done |
| 3. Complete milestone | Earth wall, pillar, turret mode, HUD and feedback polish, sound hooks, web export | Next |

## Running the game

1. Install **Godot 4.5.1** (the standard build; the .NET build is not needed). No plugins or asset packs are used.
2. In the Project Manager choose **Import**, select this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (or the ▶ button) to run.
4. **Click inside the game window** to capture the mouse and start playing. **Esc** pauses and frees the mouse.

The pause screen lists the controls and has a mouse sensitivity slider and an invert-Y option (saved
between sessions in `user://settings.cfg`).

## Controls

Every control except mouse look is an action in **Project Settings → Input Map**, so it can be
remapped there; the in-game controls panel and hints always show the current bindings. Movement keys
use physical key positions, so they stay in the same place on AZERTY and other layouts.

| Action | Default |
| --- | --- |
| Move | W A S D (or arrow keys) |
| Run (hold) | Shift |
| Jump (hold for a higher jump, tap for a hop) | Space |
| Look and aim | Mouse |
| **Rock: tear a chunk of earth out** of the floor, a wall, a cliff, a column... (click: it comes out at once) | Left mouse |
| **Rock: size of the chunk** (while aiming at earth) | Mouse wheel |
| **Rock: cut a rock sticking out of the ground free and lift it whole** (hold; a short click tears a chunk out of it instead) | Left mouse (hold) |
| **Rock: raise or lower the cut** (while cutting free) | Mouse wheel |
| **Rock: throw** (click; hold first to charge a faster throw) | Left mouse |
| **Rock: grab a loose rock** (aim at it and click, even mid-air; hold for a heavy one) | Left mouse |
| **Rock: drop it** | Right mouse |
| **Rock: push it away / pull it closer** (while holding it) | Mouse wheel |
| Reset the arena | R |
| Show or hide the controls panel | H (or F1) |
| Debug info (FPS, speed, draw calls, renderer, physics engine, water) | F3 |
| Test: hit yourself (10 damage, knockback) | K |
| Test: change the earth mastery level (1 → 2 → 3 → 4 → 1) | M |
| Pause and free the mouse | Esc |

## What to test

### Movement and camera (Stage 1)

- **Movement:** walk (5.5 m/s), run with Shift (9 m/s), stop, change direction. The 2 m grid painted on the floor helps judge speed.
- **Jumping:** hold Space for a full jump (~1.5 m) or tap it for a short hop. Jumps still work just after
  walking off a ledge, and a jump pressed slightly before landing triggers on landing.
- **Terrain:** walk up the ramp onto the 2 m platform (north-west); jump up the steps of 0.6, 1.2, 1.8 and
  2.4 m (north-east).
- **Camera:** orbit with the mouse; back into the cliffs or the platform and the camera pulls in instead of
  going through them; the view widens slightly while running.
- **Damage:** press K to hit yourself (health bar, flash, knockback, camera shake). Ten hits defeat you and
  you respawn after 2 seconds.

### Rock extraction and manipulation (Stage 2)

1. **Tear a chunk out.** Aim at the floor: an orange square marks the block of earth you will take (red
   with a reason such as "Too close" when you can't), and the hint says how many kilograms it is. Click: the
   block is torn out at once and bursts out of its pit with a dry boom (a blast of dust and chips, a jolt of
   the camera, a thump), then floats to you. On the floor one of its sides faces you; on a wall its sides are
   level. The mouse wheel sets the size before you click: the default is a block of about 50 kg; wheel down
   for a small one of about 10 kg, up for a 150 kg one that costs more energy, follows your aim slowly and
   slows you down. The burst gives every chunk the same energy, so light chunks snap out in a few hundredths
   of a second and heavy ones heave out with more inertia (the biggest takes about 0.14 s, and keeps rising
   a little after it clears the pit). The chunk is the floor itself: its top still carries the painted
   grid.
2. **Move it.** Look around: the rock follows your aim. The mouse wheel pushes it away or pulls it closer.
   You can walk, run and jump while holding it. It is a physical object: it bumps into walls and the dummy
   (swing it into the dummy for a light hit).
3. **Throw it.** Click to throw it where the crosshair points; it flies in an arc and then gravity and
   collisions take over. Hold the button before releasing to charge a faster throw (the rock pulls back and
   trembles). Heavy rocks fly slower but carry more momentum.
4. **Hit the dummy** in the middle of the arena. Damage and knockback depend on mass and speed: a small quick
   rock does ~7 damage and barely moves it; a charged throw pushes it further; a big boulder does ~35 and
   knocks it several metres. Damage numbers pop up and its health bar drops. After being knocked away it
   hops back to its post. At 0 health it collapses and respawns.
5. **Reuse rocks.** Aim at a loose rock (it gets a white outline) and click to grab it again, even one still
   flying. Right-click drops the rock you hold.
6. **Energy** (orange bar under health) pays for tearing rocks out, grabbing them and charged throws; it
   regenerates after a short pause.
7. **Reset** with R: removes the rocks, restores the terrain, and puts you and the dummy back at full health.

### The arena is matter (terrain step)

1. **Real holes.** Look into the hole a chunk left: a square pit with straight walls, the chunk's shape, as
   deep as the chunk was. Walk into it; throw rocks into it. Holes stay until you reset.
2. **Dig.** Stand a step back from a pit and pull again from its bottom (from beside it you see the far half
   of the bottom, past the near wall): it gets deeper. The top 1.4 m is
   brown soil; below it is grey stone, which is heavier (the hint shows more kilograms for the same
   size). At 5.4 m you reach dark bedrock: "Bedrock is too hard to pull".
3. **You get what is there.** The chunk is the matter the gripped region really holds. Pull from the edge
   of a hole, the top of a thin cover wall or the corner of a step and you get less, so a lighter rock.
   Where there is too little, the hint says "Not enough earth here".
4. **Any surface.** Pull chunks out of the platform's side, the steps, the ramp, the cover walls, the
   columns and the cliff faces (the invisible boundary doesn't block the crosshair). They come out towards
   you and keep their material: cut stone, reddish cliff rock.
5. **Collapse.** Take enough out of the base of a column (pull chunks from all around it, near the floor)
   and the part above has nothing holding it up: it breaks off as one rock and topples, and can crush the
   dummy. At almost two tonnes it takes a hold of the button to lift (see "Big rocks" below); at mastery 1
   it is too heavy ("Too heavy to lift"). Cut under a cover wall and it drops the same way.
6. **Nothing vanishes.** Rocks stay where they land. Beyond 20 rocks, the oldest one lying still settles
   back into the ground where it lies (a puff of dust, then a mound you can dig again), so the matter is
   never lost. Only crumbs of less than 15 litres turn to dust.

### Big rocks: cut free and lifted whole

Rock that sticks out of the ground can be taken whole: the columns (~2.1 t), the steps (300 kg to
1.2 t), the cover walls (~470 kg), the platform with its ramp (~24 t), and four natural outcrops: a
half-sunk boulder west of the ring (~490 kg), a big rounded tor north-east (~3 t), a leaning spire
north (~850 kg) and a slab standing on edge south-east (~375 kg). The cliffs and the open floor are
too big to be taken whole.

1. **Aim at one.** Besides the usual square (the chunk a click tears out), a faint outline traces the
   whole rock, and the hint offers "hold Left Mouse to lift it whole (2.1 t)". If it is beyond your
   strength the outline is red and the hint says so ("Too heavy to lift whole (3.0 t, you can lift
   2.5 t)").
2. **Click or hold.** A short click still tears a chunk out of it. Holding the button past a quarter of
   a second starts cutting the whole of it free: its edges light up, a bright line marks the cut (level
   with the ground where it stands), and a glow climbs from the cut to its top as the charge fills (also
   shown on the crosshair). The rock trembles, dust trickles from the cut, the ground rumbles and you move
   slowly. Letting go before the end cancels it, at no cost.
3. **The charge depends on its weight and your strength.** Rock up to 300 kg comes almost at once; a
   column takes about 2 s at mastery 2, the heaviest you can lift about 2.4 s.
4. **Take only the top.** While cutting, the mouse wheel raises (or lowers) the cut a third of a metre per
   notch: only the part above comes free, and the stump stays.
5. **It comes free** with a deep crack and a blast of dust: a real piece of the terrain, weighing what was
   shown, leaving a flat cut (flush with the floor for a column). It heaves up where it stood, then comes
   to you: big rock floats to your left so it doesn't hide the crosshair, and the camera steps back.
6. **Holding heavy rock is an effort.** Above 300 kg (more at higher mastery) it slows you down, energy
   drains while you hold it and doesn't come back, and when the bar is empty it slips from your grip.
   Thrown, it flies slowly but hits very hard.
7. **Loose heavy rock** (a column you dropped, one that toppled) is lifted the same way: hold the button.
8. **Mastery.** Press M to change the earth mastery level (shown under the energy bar):

   | Mastery | Lifts up to | Lifted at once (no charge, no drain) | What it opens up |
   | --- | --- | --- | --- |
   | 1 | 600 kg | 300 kg | the slab, the boulder, cover walls, small steps |
   | 2 (start) | 2.5 t | 300 kg | columns, the spire, every step |
   | 3 | 10 t | 1.2 t | the tor; a column comes in 0.6 s |
   | 4 | 30 t | 3.6 t | the platform; a column comes at once |

9. **You can't cut free what you stand on** ("You're standing on it"): try it on the platform at mastery 4.

### Water

There are no new controls yet: the water reacts to what earth magic and bodies do to it. Press F3 to
watch it: the total volume of water in the arena (77.22 m³), how many tiles of it are moving, and what
it costs per frame.

1. **The pond**, south-west (from the start, turn left and look behind you): clear at its edges, dark
   in the middle (1.6 m deep), small ripples, the sun glinting, a broken line of foam along the shore.
   Still water costs nothing: F3 says "0 tiles moving".
2. **Throw a rock in.** It splashes (a plume and a ring of spray, a plop or a heavy splash), sends
   waves out that bounce off the banks, and sinks slowly to the bottom: the water holds it up and
   slows it down. Lying there, it pushes the water aside: the pond rises by what it displaces. About
   8 seconds later the pond is still again.
3. **Wade and swim.** Walk in from the shore: you slow down as the water gets deeper, and you push
   waves in front of you. In the middle you swim with your head out of the water (Space kicks you up,
   enough to climb out onto a low bank). Jump in from the bank for a splash. The camera never goes
   under the surface.
4. **Dig beside the pond.** Tear chunks out of its bank: the water pours into the hole and the pond
   goes down a little. Aim at the pond: the target is its bed, under the water. A chunk pulled out of
   the bed bursts out of the water with a splash, and the water fills the hole it left.
5. **The cistern**, west, beside the column: a stone tank full of water. The lighter, earth-coloured
   block in the middle of its south wall is a plug of soil, and a dry channel runs from it down to the
   pond. Stand in front of it and tear a chunk out of the plug about half-way up: the water pours out
   through the hole (even with the top of the wall still over it), foaming, fills the ditch, floods the
   floor around and runs down the channel into the pond. Or hold the button on the cistern to cut the
   whole of it free (1.7 t, mastery 2): its water drops out of it onto the floor.
6. **The rock pool**, north-east, past the tor: a small, shallow one.
7. **Nothing is lost.** Whatever you do, the total in F3 doesn't change: water that leaves a pond is in
   a hole, the channel or a puddle. R puts every drop back where it was.

## Tuning

Most values are exported, so they can be changed in the Inspector:

- **Rock ability:** open `data/magic/earth/rock_manipulation.tres` for range, the chunk shape (`Block`, the
  default, or `Lump`: the earlier rounded, irregular chunks that leave bowls), the chunk size (default,
  smallest, biggest and the wheel step), the minimum chunk, energy costs (base and per kg), the burst out
  of the ground (`Rising`: its energy, which sets how much slower heavy chunks rise, speed limits, the
  speed kept as it clears the hole, the tilt), `Lifting heavy rock` (the weight each mastery level can
  lift, what is lifted at once, the charge times, how long a hold cuts free instead of tearing a chunk out,
  lifting costs, the energy drain while holding, the heave), hold distance and force (and how it grows for
  big rock), how much heavy rock slows you, throw energy, speeds (and the slowest a heavy rock is hurled)
  and charge. How hard the camera jolts and trembles is in `main.gd` (`_on_world_effect`); the dust and
  chips in `vfx.gd`; the boom and the rumble in `src/audio/sfx.gd`.
- **Finding rock that sticks out:** constants at the top of `src/terrain/voxel_terrain.gd` (`OUTCROP_...`:
  how far it may reach, how sudden a widening marks the ground, the smallest piece worth taking whole).
- **Water:** how it moves is set by the constants at the top of `src/water/water_field.gd`: how fast
  waves die down (`DAMPING`) and the last ripples (`SETTLE_...`), the fastest it runs, how deep a
  puddle stays (`PUDDLE_DEPTH`), when a sheet clings to the ground (`FILM_...`), when a tile of it falls
  asleep and wakes (`SLEEP_...`, `WAKE_HEAD`), when it is simulated at 60 or 30 steps a second
  (`SLOW_RATE`), and its mass per cubic metre (`DENSITY`). Where the water is and how much: the
  `POND_...`, `CISTERN_...`, `PLUG_WIDTH`, `CHANNEL_...` and `POOL_...` constants in
  `src/arena/arena.gd`. Its look (colours, clarity, ripples, foam, sky reflection): the uniforms of
  `assets/shaders/water.gdshader` (and `water_blob.gdshader` for a mass of water in the air). How the
  water holds up and slows rocks: `WATER_DRAG...` in `src/objects/physical_object.gd`. Wading and
  swimming: the `Water` group of the `Player` node. The splash: `_splash()` in `vfx.gd` and
  `_make_splash()` in `sfx.gd`.
- **Terrain layout and depth:** constants at the top of `src/arena/arena.gd` (grid spacing, floor level, soil
  depth, bedrock height, extent). The shapes of the platform, steps, columns, cliffs and natural outcrops
  (`_add_outcrops()`: where they are, their size, how deep they sit) are built in the same file.
- **Materials:** colours and mass per cubic metre of soil, stone, cut stone, cliff rock and bedrock in
  `src/terrain/terrain_materials.gd`.
- **Element and energy:** `data/magic/earth/earth.tres` lists the earth abilities; the `Magic` node in
  `scenes/characters/player.tscn` has the energy pool and regeneration, and the mastery level.
- **Impacts:** damage per momentum, knockback share and minimum impact speed are on `PhysicalObject`
  (`src/objects/physical_object.gd`).
- **Movement, jump, knockback, health:** the `Player` node in `scenes/main.tscn` (script `game_character.gd`).
  The dummy's values are in `scenes/characters/training_dummy.tscn`.
- **Camera:** distance, shoulder offset, field of view, smoothing, pitch limits: the `CameraRig` node.
- **Spawn points:** move or rotate the `Player` and `TrainingDummy` nodes in `scenes/main.tscn`.

## Automated smoke test

`tests/smoke_test.gd` runs the real game with simulated input and checks movement, jumping, mouse look,
damage, respawn, reset, terrain features, camera collision, the rock ability against the dummy (instant
extraction, the burst out of the hole and how heavier chunks rise more slowly, chunk sizes with the wheel,
pushing and pulling with the wheel, throw accuracy, knockback versus mass and speed, grabbing, dropping,
energy, object limits, the dummy's respawn) and the terrain itself: a real hole whose volume and mass match the chunk,
digging deeper into stone, bedrock, block-shaped chunks by default and rounded lumps when chosen, pits that keep
the block's square corners, chunks from a column and a cliff face, a column collapsing, a rock settling back into
the ground, and the reset restoring everything. It also checks big rocks: every piece sticking out of the ground
found whole and cut level with the floor (and the floor and cliffs not), a column cut free after a charge that
matches its weight, weighing what was shown and leaving the floor flat, a hold that lets go early changing
nothing, a click still tearing a chunk out, the wheel raising the cut, energy draining while holding until the
rock slips, the camera stepping back, the limits of each mastery level and the test key, lifting a fallen
column by holding, and refusing to cut free what you stand on. And the water: the pond, the cistern
and the pool at their levels and costing nothing at rest, a trench dug from the pond filling while the
pond goes down, the cistern's plug pulled out (a hole under the top of its wall) pouring down the
channel into the pond, a rock splashing in, sinking slowly, taking as much room in the water as it fills
and the pond calming down again, what a disturbed pond and a flood cost, wading and swimming with the
camera kept above the water, a mass of water taken out and splashing back into a puddle, a chunk pulled
out of the pond's bed bursting out with a splash, not a drop lost or made at any point, and the reset
putting all the water back (142 checks):

```bash
godot --headless --path . --script tests/smoke_test.gd
```

Replace `godot` with the path to your Godot 4.5.1 executable. The exit code is 0 when everything passes.

## Web export

An export preset named **Web** is included (single-threaded build, so no special server headers are needed).

1. In the editor: **Editor → Manage Export Templates → Download and Install** (once).
2. **Project → Export…**, select **Web**, click **Export Project** and save as `build/web/index.html`.
3. Serve the folder over HTTP. Opening `index.html` directly from disk does not work:

   ```bash
   python3 -m http.server 8000 --directory build/web
   ```

4. Open <http://localhost:8000> in Chrome, click the page to capture the mouse, and press F3 to see the frame rate.

The `build/` folder is ignored by git, and its `.gdignore` file stops Godot from importing exported files.

## Project structure

```
project.godot                  Compatibility renderer, Jolt physics, Input Map, layer names
scenes/
  main.tscn                    Main → World (Arena, Characters, Spawned), CameraRig, Effects, TargetMarker, Hud
  characters/player.tscn       Player: body, collision, Visual, PlayerInput, Magic (earth)
  characters/training_dummy.tscn
data/magic/earth/              earth.tres (element), rock_manipulation.tres (ability tuning)
src/
  core/                        main.gd (pause, mouse capture, keys), world.gd (spawning, limits, settling,
                               reset, effect events), game_actions.gd, physics_layers.gd, hit.gd, surface.gd,
                               ballistics.gd
  arena/arena.gd               Builds the arena: the terrain's layout (floor layers, cliffs, platform, ramp,
                               steps, cover, columns, natural outcrops, the pond, cistern, channel and pool),
                               its water, the invisible boundary, sky, sun and backdrop
  terrain/                     voxel_terrain.gd (chunks, extract, collapse, deposit, outcrops and cutting them
                               free, reset), voxel_grid.gd, surface_nets.gd (meshing), terrain_carve.gd,
                               terrain_piece.gd, terrain_outcrop.gd, terrain_materials.gd
  water/                       water_field.gd (the water lying on the terrain: simulation, ground, bodies in
                               it, taking and adding water), water_surface.gd (draws it), water_blob.gd (a
                               mass of water out of its pond)
  characters/                  game_character.gd (movement, health, knockback), character_intent.gd,
                               intent_button.gd, character_controller.gd, player_input.gd, character_visual.gd,
                               training_dummy_controller.gd, training_dummy_visual.gd
  magic/                       magic_system.gd, ability.gd, ability_definition.gd (generic magic contract)
    elemental/                 elemental_magic.gd, element_definition.gd
      earth/                   rock_manipulation_ability.gd, rock_manipulation_definition.gd
  objects/                     physical_object.gd (holdable, throwable, impacts), rock.gd
  camera/camera_rig.gd         Third-person orbit camera, wall collision, aim ray
  ui/                          hud.gd (bars, abilities, hints, controls, pause screen), crosshair.gd
  visuals/                     vfx.gd, target_marker.gd, health_bar_3d.gd, rock_mesh.gd, game_materials.gd
  audio/sfx.gd                 Placeholder sounds synthesised in code (the boom of a chunk torn out or a rock
                               cut free, the rumble of rock straining against the ground, splashes)
assets/shaders/                terrain, water, water blob, stone, highlight, outcrop glow and outline, and health
                               bar shaders
tests/smoke_test.gd            Automated checks (not included in exports)
docs/                          Design vision, milestone brief, architecture
```

See [`docs/architecture.md`](docs/architecture.md) for how these fit together: game logic is separate from
input and presentation; `MagicSystem` is a generic contract and elemental magic is one kind of it; abilities
are configured by data; and shared `PhysicalObject` / `Hit` / `World` types let everything interact.

## Known limitations

Water:

- The water is a height field: one water surface per column of the terrain grid (1/3 m). Water can't
  lie under other water or be held up under a ceiling, and water pouring off an edge is drawn as a
  steep slope of water with foam rather than a falling sheet. Water does pour through a hole in a wall
  and under an overhang. Tunnels dug later will need the model extended.
- Cost: still water costs nothing (checking the bodies near it is about 0.05 ms per frame). After a
  rock splashes into the pond, about 0.3 ms per frame (in the game window) for the 8 seconds until it
  is still again. Emptying the cistern is the heaviest case: about 1 to 1.5 ms per frame for the
  first half minute, then a few tenths of a millisecond while the last sheets on the floor drain into
  the channel, which can take a few minutes. Headless runs of the smoke test measure about three times
  more (Windows slows background processes).
- Spilt water stays: on flat ground it spreads into a sheet one to three centimetres deep and stops
  there. Nothing soaks into the soil or dries up yet.
- Every rock is heavier than water, so nothing floats; things only sink more slowly. Rocks and
  characters push the water aside as simple shapes (rocks as the oval that fits their box, characters
  as a cylinder).
- Swimming is basic: no diving, and you swim at the surface wherever the water is deeper than about
  1.35 m.
- A rock or a cistern lifted out of the water doesn't carry water with it: lift the cistern whole and
  its water spills.
- There is no refraction: the bottom is seen through the water straight, tinted by its depth.
- The water uses float textures (drawn by the vertex shader); it hasn't been tried in the web export
  yet.

Earth and the rest:

- Placeholder art only (primitive shapes, procedural stone). The only sounds are placeholders generated in
  code: a boom when a chunk is torn out or a rock is cut free, and a rumble while one is being cut free;
  sound hooks for everything else come in Stage 3.
- A rock is cut free with a level cut, where it meets the ground. Rock jutting sideways out of a wall or a
  cliff can't be taken whole yet (it would need a tilted cut); chunks can still be torn out of it.
- Big rocks collide as their convex hull (the shape wrapped tight around them). That is right for columns,
  walls, steps and boulders; a hooked or arched rock would collide as if its gaps were filled.
- Aiming at a very big piece for the first time (the platform, at mastery 3 and 4) costs a hitch of a few
  dozen milliseconds while the game works out its shape and draws its outline; cutting it free, another.
- Mastery has no progression yet: it is set on the player's `Magic` node or changed with M.
- The terrain has a resolution of 1/3 m. Its mesh keeps edges and corners sharp, so a pit has the block's square
  shape, but where a pit is turned relative to the terrain grid its inside corners and bottom edges are a little
  uneven (a few centimetres), a small block (under half a metre) still leaves a rougher hole than the block
  itself, and a rock that settles back into the ground becomes a softer mound than the rock was.
- You can dig a pit deeper than you can jump out of (1.5 m), and you can't pull from right under your feet,
  so once at the bottom you are stuck until you press R. Raising earth (pillars, Stage 3) will fix this.
- Tearing out a chunk does about 18 ms of work on the frame you click (more in a browser): a small hitch.
  Building the terrain adds about a second to start-up on desktop.
- The web export hasn't been re-tested since the terrain was added. The terrain uses about 70 MB of memory
  (measured on desktop), mostly its grid, the copy kept for the reset, and its collision shapes.
- You can dig into the cliffs but not walk into them: the invisible boundary stays at the arena's edge.
- A rock lying on another rock (rather than on the ground) can't settle; past the limit it crumbles instead.
- The distant mesas and the plain outside the cliffs are backdrop, out of reach.
- When the player backs into a wall, the camera moves close and the character can fill much of the screen.
- The boundary collision is a flat invisible wall, so characters can overlap rock bumps on the cliffs slightly.
- Your own thrown rock can hurt you if it bounces back after its first third of a second of flight.
- K (hit yourself) is a testing aid and will be removed once the dummy can attack (turret mode, Stage 3).
