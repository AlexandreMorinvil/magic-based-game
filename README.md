# Elemental Combat Game

A 3D elemental combat game made with **Godot 4.5.1** (GDScript, Compatibility renderer, runs on
desktop and in the browser). Players fight by physically manipulating elements: pulling rock out of
the ground, holding it, moving it and launching it.

- Long-term vision: [`docs/game_design.md`](docs/game_design.md)
- Current milestone brief: [`docs/milestone_1.md`](docs/milestone_1.md)
- How the code is organised and why: [`docs/architecture.md`](docs/architecture.md)

## Status

**Milestone 1 (earth combat prototype), Stage 2 of 3 done.**

| Stage | Content | State |
| --- | --- | --- |
| 1. Foundation | Project setup, arena, third-person controller, camera, reset key | Done |
| 2. First ability | Magic and ability system, rock extraction and manipulation, training dummy | Done |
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
| **Rock: pull one out of the ground** (hold; the longer you hold, the bigger it gets) | Left mouse |
| **Rock: throw** (click; hold first to charge a faster throw) | Left mouse |
| **Rock: grab a loose rock** (aim at it and click, even mid-air) | Left mouse |
| **Rock: drop it / cancel a pull** | Right mouse |
| **Rock: push it away / pull it closer** | Mouse wheel |
| Reset the arena | R |
| Show or hide the controls panel | H (or F1) |
| Debug info (FPS, speed, draw calls, renderer, physics engine) | F3 |
| Test: hit yourself (10 damage, knockback) | K |
| Pause and free the mouse | Esc |

## What to test

### Movement and camera (Stage 1)

- **Movement:** walk (5.5 m/s), run with Shift (9 m/s), stop, change direction. The 2 m floor tiles help judge speed.
- **Jumping:** hold Space for a full jump (~1.5 m) or tap it for a short hop. Jumps still work just after
  walking off a ledge, and a jump pressed slightly before landing triggers on landing.
- **Terrain:** walk up the ramp onto the 2 m platform (north-west); jump up the steps of 0.6, 1.2, 1.8 and
  2.4 m (north-east).
- **Camera:** orbit with the mouse; back into the cliffs or the platform and the camera pulls in instead of
  going through them; the view widens slightly while running.
- **Damage:** press K to hit yourself (health bar, flash, knockback, camera shake). Ten hits defeat you and
  you respawn after 2 seconds.

### Rock extraction and manipulation (Stage 2)

1. **Pull a rock out.** Aim at the floor: an orange ring marks where the rock will come from (red with a
   reason such as "Too close" when it can't). Hold the left mouse button: the rock rises out of the ground,
   growing while you hold (the arc around the crosshair shows how much), and you raise your arms. Release:
   it breaks free and floats to you, leaving a hollow in the ground. A quick click gives a small 10 kg rock;
   about a second gives a 140 kg boulder that costs more energy, follows your aim slowly and slows you down.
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
6. **Energy** (orange bar under health) pays for pulling rocks, grabbing them and charged throws; it
   regenerates after a short pause.
7. **Reset** with R: removes rocks and hollows, and puts you and the dummy back at full health.

Up to 20 rocks exist at once (the oldest crumbles away first) and loose rocks dissolve after resting for
90 seconds. This keeps the physics cheap in the browser.

## Tuning

Most values are exported, so they can be changed in the Inspector:

- **Rock ability:** open `data/magic/earth/rock_manipulation.tres` for range, pull time, rock sizes and masses,
  energy costs, hold distance and force, throw energy, speeds and charge.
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
damage, respawn, reset, terrain, camera collision, and the rock ability against the dummy: extraction and its
mark, rock sizes, the wheel, throw accuracy, knockback versus mass and speed, grabbing, dropping, energy,
object limits and the dummy's respawn (60 checks):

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
  core/                        main.gd (pause, mouse capture, keys), world.gd (spawning, limits, reset,
                               effect events), game_actions.gd, physics_layers.gd, hit.gd, surface.gd, ballistics.gd
  arena/arena.gd               Builds the arena: floor, cliffs, platform, ramp, steps, cover, sky and sun
  characters/                  game_character.gd (movement, health, knockback), character_intent.gd,
                               intent_button.gd, character_controller.gd, player_input.gd, character_visual.gd,
                               training_dummy_controller.gd, training_dummy_visual.gd
  magic/                       magic_system.gd, ability.gd, ability_definition.gd (generic magic contract)
    elemental/                 elemental_magic.gd, element_definition.gd
      earth/                   rock_manipulation_ability.gd, rock_manipulation_definition.gd
  objects/                     physical_object.gd (holdable, throwable, impacts), rock.gd, ground_mark.gd
  camera/camera_rig.gd         Third-person orbit camera, wall collision, aim ray
  ui/                          hud.gd (bars, abilities, hints, controls, pause screen), crosshair.gd
  visuals/                     vfx.gd, target_marker.gd, health_bar_3d.gd, rock_mesh.gd, game_materials.gd
assets/shaders/                ground, stone, highlight and health bar shaders
tests/smoke_test.gd            Automated checks (not included in exports)
docs/                          Design vision, milestone brief, architecture
```

See [`docs/architecture.md`](docs/architecture.md) for how these fit together: game logic is separate from
input and presentation; `MagicSystem` is a generic contract and elemental magic is one kind of it; abilities
are configured by data; and shared `PhysicalObject` / `Hit` / `World` types let everything interact.

## Known limitations

- Placeholder art only (primitive shapes, procedural stone). No sound yet: sound hooks come in Stage 3.
- When the player backs into a wall, the camera moves close and the character can fill much of the screen.
- The boundary collision is a flat invisible wall, so characters can overlap rock bumps on the cliffs slightly.
- Your own thrown rock can hurt you if it bounces back after its first third of a second of flight.
- K (hit yourself) is a testing aid and will be removed once the dummy can attack (turret mode, Stage 3).
