# Elemental Combat Game

A 3D elemental combat game made with **Godot 4.5.1** (GDScript, Compatibility renderer, runs on
desktop and in the browser). Players fight by physically manipulating elements: pulling rock out of
the ground, holding it, moving it and launching it.

- Long-term vision: [`docs/game_design.md`](docs/game_design.md)
- Current milestone brief: [`docs/milestone_1.md`](docs/milestone_1.md)

## Status

**Milestone 1 (earth combat prototype), Stage 1 of 3: foundation.**

| Stage | Content | State |
| --- | --- | --- |
| 1. Foundation | Project setup, arena, third-person controller, camera, reset key | Done |
| 2. First ability | Ability system, rock extraction and manipulation, training dummy | Next |
| 3. Complete milestone | Earth wall, pillar, turret mode, HUD, feedback, web export | Later |

## Running the game

1. Install **Godot 4.5.1** (the standard build; the .NET build is not needed). No plugins or asset packs are used.
2. In the Project Manager choose **Import**, select this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (or the ▶ button) to run.
4. **Click inside the game window** to capture the mouse and start playing. **Esc** pauses and frees the mouse.

The pause screen lists the controls and has a mouse sensitivity slider and an invert-Y option (saved
between sessions in `user://settings.cfg`).

## Controls

Every control except mouse look is an action in **Project Settings → Input Map**, so it can be
remapped there; the in-game controls panel always shows the current bindings. Movement keys use
physical key positions, so they stay in the same place on AZERTY and other layouts.

| Action | Default key |
| --- | --- |
| Move | W A S D (or arrow keys) |
| Run (hold) | Shift |
| Jump (hold for a higher jump, tap for a hop) | Space |
| Look and aim | Mouse |
| Reset the arena | R |
| Show or hide the controls panel | H (or F1) |
| Debug info (FPS, speed, renderer, physics engine) | F3 |
| Test: hit yourself (10 damage, knockback) | K |
| Pause and free the mouse | Esc |

## What to test in Stage 1

- **Movement:** walk (5.5 m/s), run with Shift (9 m/s), stop, change direction. The 2 m floor tiles help judge speed.
- **Jumping:** hold Space for a full jump (~1.5 m) or tap it for a short hop. Jumps still work just after
  walking off a ledge, and a jump pressed slightly before landing triggers on landing.
- **Terrain:** walk up the ramp onto the 2 m platform (north-west); jump up the steps of 0.6, 1.2, 1.8 and
  2.4 m (north-east); the 1.8 m step can only be reached from the 1.2 m one.
- **Camera:** orbit with the mouse; back into the cliffs or the platform and the camera pulls in instead of
  going through them; the view widens slightly while running.
- **Damage and knockback:** press K to hit yourself (health bar, flash, knockback, camera shake). Ten hits
  defeat the character, which respawns after 2 seconds.
- **Reset:** press R anywhere to put the player back at the start with full health. From Stage 2 on, it also
  removes rocks, walls, pillars, fragments and extraction marks.

## Tuning

Most feel parameters are exported, so they can be changed in the Inspector:

- **Movement, jump, knockback, health:** select `World/Characters/Player` in `scenes/main.tscn`
  (script `src/characters/game_character.gd`).
- **Camera:** distance, shoulder offset, field of view, follow smoothing, pitch limits, sensitivity:
  the `CameraRig` node (`src/camera/camera_rig.gd`).
- **Spawn point:** move or rotate the `Player` node in `scenes/main.tscn`; the character starts where it is placed.
- **Arena look:** the `Arena` node's `layout_seed` reshuffles the cliffs. The arena is built from code and is
  also drawn in the editor.

## Automated smoke test

`tests/smoke_test.gd` runs the real game with simulated input and checks movement speeds, jump heights, jump
buffering, mouse look, damage, respawn, reset, terrain and camera collision (31 checks):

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
project.godot              Settings: Compatibility renderer, Jolt physics, Input Map, layer names
scenes/
  main.tscn                Main → World (Arena, Characters, Spawned) + CameraRig + Hud
  characters/player.tscn   Player: CharacterBody3D + collision + Visual + PlayerInput
src/
  core/                    main.gd (pause, mouse capture, global keys), world.gd (spawning, reset),
                           game_actions.gd (Input Map action names), physics_layers.gd, hit.gd, surface.gd
  arena/arena.gd           Builds the arena: floor, cliffs, platform, ramp, steps, cover, sky and sun
  characters/              game_character.gd (movement physics, health, knockback),
                           character_intent.gd, character_controller.gd, player_input.gd, character_visual.gd
  camera/camera_rig.gd     Third-person orbit camera, wall collision, aim ray
  ui/                      hud.gd (health, controls panel, debug info, pause screen), crosshair.gd
  visuals/                 rock_mesh.gd (procedural low-poly rocks), game_materials.gd
assets/shaders/            ground.gdshader (arena floor), stone.gdshader (rock and stone)
tests/smoke_test.gd        Automated checks (not included in exports)
docs/                      Design vision and milestone brief
```

### How the pieces fit

- **Game logic is separate from input and visuals.** `GameCharacter` never reads the keyboard or mouse. Each
  physics tick it asks its `CharacterController` child to fill a `CharacterIntent` (move direction, run,
  jump, aim ray) and then simulates. `PlayerInput` is the controller for the local player; the training
  dummy and, later, network peers or AI plug in as other controllers.
- **Presentation only reads state.** `CharacterVisual` (body and procedural animation), `CameraRig` and `Hud`
  read the character and react to its signals (`damaged`, `landed`, `died`...) without changing it.
- **Everything created during play goes into `World/Spawned`**, which is what makes the reset complete.
- **Shared physical vocabulary:** `Hit` (damage, impulse in kg·m/s, point, source) is how anything hurts
  anything, so future elements and non-elemental magic can share characters and objects. `Surface` tags what
  bodies are made of (the arena floor is extractable earth); `PhysicsLayers` names the collision layers.
- **Smoothness:** physics runs at 60 Hz with physics interpolation enabled, and the camera follows the
  interpolated player every rendered frame, so movement stays smooth on 120/144 Hz screens.

The magic and ability architecture arrives in Stage 2 and will be documented then.

## Known limitations (Stage 1)

- Placeholder art only: primitive-shape character, procedural stone materials. No sound yet; sound hooks come in Stage 3.
- Abilities, the training dummy and the ground-target marker come in Stages 2 and 3. The crosshair and aim ray
  are already in place.
- When the player backs into a wall, the camera moves close and the character can fill much of the screen.
- The boundary collision is a flat invisible wall, so the character can overlap rock bumps on the cliffs slightly.
- K (hit yourself) is a testing aid and will be removed or hidden once the dummy can attack.
