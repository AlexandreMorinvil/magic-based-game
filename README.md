# Elemental Combat Game

A 3D elemental combat game made with **Godot 4.5.1** (GDScript, Compatibility renderer, runs on
desktop and in the browser). Players fight by physically manipulating elements: tearing chunks of
earth out of the ground, holding them, moving them and launching them.

The arena is made of matter, not props: the floor, the cliffs, the platform, the columns, everything
solid can be dug into, pulled apart and broken, and every change stays until the arena is reset.

- Long-term vision: [`docs/game_design.md`](docs/game_design.md)
- Current milestone brief: [`docs/milestone_1.md`](docs/milestone_1.md)
- How the code is organised and why: [`docs/architecture.md`](docs/architecture.md)

## Status

**Milestone 1 (earth combat prototype), Stage 2 of 3 done, plus the terrain step.**

| Stage | Content | State |
| --- | --- | --- |
| 1. Foundation | Project setup, arena, third-person controller, camera, reset key | Done |
| 2. First ability | Magic and ability system, rock extraction and manipulation, training dummy | Done |
| Terrain | The whole arena is matter: real holes, digging down to bedrock, chunks from any surface, collapse, nothing vanishes | Done |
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
| **Rock: throw** (click; hold first to charge a faster throw) | Left mouse |
| **Rock: grab a loose rock** (aim at it and click, even mid-air) | Left mouse |
| **Rock: drop it** | Right mouse |
| **Rock: push it away / pull it closer** (while holding it) | Mouse wheel |
| Reset the arena | R |
| Show or hide the controls panel | H (or F1) |
| Debug info (FPS, speed, draw calls, renderer, physics engine) | F3 |
| Test: hit yourself (10 damage, knockback) | K |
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
   dummy. At almost two tonnes it is too heavy to lift ("Too heavy to lift"). Cut under a cover wall and it
   drops the same way.
6. **Nothing vanishes.** Rocks stay where they land. Beyond 20 rocks, the oldest one lying still settles
   back into the ground where it lies (a puff of dust, then a mound you can dig again), so the matter is
   never lost. Only crumbs of less than 15 litres turn to dust.

## Tuning

Most values are exported, so they can be changed in the Inspector:

- **Rock ability:** open `data/magic/earth/rock_manipulation.tres` for range, the chunk shape (`Block`, the
  default, or `Lump`: the earlier rounded, irregular chunks that leave bowls), the chunk size (default,
  smallest, biggest and the wheel step), the minimum chunk, energy costs (base and per kg), the heaviest rock
  you can lift, the burst out of the ground (`Rising`: its energy, which sets how much slower heavy chunks
  rise, speed limits, the speed kept as it clears the hole, the tilt), hold distance and force, throw
  energy, speeds and charge. How hard the camera jolts is in `main.gd` (`_on_world_effect`); the dust and
  chips in `vfx.gd`; the boom in `src/audio/sfx.gd`.
- **Terrain layout and depth:** constants at the top of `src/arena/arena.gd` (grid spacing, floor level, soil
  depth, bedrock height, extent). The shapes of the platform, steps, columns and cliffs are built in the same
  file.
- **Materials:** colours and mass per cubic metre of soil, stone, cut stone, cliff rock and bedrock in
  `src/terrain/terrain_materials.gd`.
- **Element and energy:** `data/magic/earth/earth.tres` lists the earth abilities; the `Magic` node in
  `scenes/characters/player.tscn` has the energy pool and regeneration.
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
the ground, and the reset restoring everything (83 checks):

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
                               steps, cover, columns), the invisible boundary, sky, sun and backdrop
  terrain/                     voxel_terrain.gd (chunks, extract, collapse, deposit, reset), voxel_grid.gd,
                               surface_nets.gd (meshing), terrain_carve.gd, terrain_piece.gd, terrain_materials.gd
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
  audio/sfx.gd                 Placeholder sounds synthesised in code (the boom of a chunk torn out)
assets/shaders/                terrain, stone, highlight and health bar shaders
tests/smoke_test.gd            Automated checks (not included in exports)
docs/                          Design vision, milestone brief, architecture
```

See [`docs/architecture.md`](docs/architecture.md) for how these fit together: game logic is separate from
input and presentation; `MagicSystem` is a generic contract and elemental magic is one kind of it; abilities
are configured by data; and shared `PhysicalObject` / `Hit` / `World` types let everything interact.

## Known limitations

- Placeholder art only (primitive shapes, procedural stone). The only sound is a placeholder boom, generated
  in code, when a chunk is torn out; sound hooks for everything else come in Stage 3.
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
