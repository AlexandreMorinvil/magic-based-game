# Elemental Combat Game — Milestone 1: Earth Combat Prototype

## 1. Context

I am building a 3D elemental combat game in **Godot [4.5.1 — replace with your exact version]**, using **GDScript** and the **Compatibility renderer**, so the game can be exported both to the web and to desktop.

Players fight by manipulating elements. This is inspired by "bending" in Avatar: The Last Airbender, but the game has its own identity and style. Later I will add other, non-elemental magic systems that players can choose between.

The full long-term vision is in `docs/game_design.md`. Read it for context, especially Section 3 (Core Gameplay Philosophy) and Section 4.1 (Earth). **Implement only what this prompt defines as Milestone 1.** Everything else in that document is for later.

The idea that matters most: powers should feel like **manipulating physical material**, not like pressing a button to fire a predefined projectile. A rock is pulled out of the ground, held, moved and launched, and once it exists it is a real physical object in the world.

## 2. Work in Stages

Build the milestone in three stages. At the end of each stage, stop and give me:

- A short summary of what you built and changed.
- Step-by-step instructions to run and test it.
- Known issues or limitations.

**Do not start the next stage until I confirm.** I will test and may ask for changes first.

- **Stage 1: Foundation.** Project setup, arena, third-person character controller, camera, arena reset key.
- **Stage 2: First ability.** The ability system, Ability 1 (Rock Extraction and Manipulation), and the training dummy. Briefly explain the architecture you chose (see Section 5).
- **Stage 3: Complete the milestone.** Abilities 2 and 3, turret mode, HUD, feedback effects, README, and a tested web export.

## 3. Milestone Scope

Items marked **(if practical)** are nice to have. Skip them if they would cost a lot of time or complexity, and tell me if you skipped them.

### Arena

- One small 3D combat arena with enough open space for movement, projectiles and structures.
- A ground surface rocks can be extracted from.
- Basic lighting and placeholder geometry.
- A reset key that restores the arena: removes created rocks, walls, pillars, fragments and extraction marks, and resets the player and dummy.

### Player Character

- Third-person character controller: walk, run, jump.
- Third-person camera with mouse-controlled rotation.
- Intuitive aiming and ground targeting.
- Responsive movement while using abilities.
- Health, damage and knockback.

### Ability 1: Rock Extraction and Manipulation

- Extract a rock visibly from the ground at a targeted location.
- Hold and levitate it in front of or near the player.
- Control its position and aiming direction while holding it.
- Launch it with physical momentum.
- After release, gravity and collisions affect it.
- Damage and knockback on impact depend on mass and velocity.
- Extraction leaves a visible mark on the ground (see "Environment Modification" below).
- **(if practical)** Pick up and launch rocks that were already released.
- **(if practical)** Different rock sizes, where bigger rocks are heavier, slower to accelerate and hit harder.

### Ability 2: Earth Wall

- Raise a wall progressively from a targeted ground location, facing the direction the player is aiming.
- It is a real physical obstacle that blocks characters and projectiles.
- It stays in the arena after creation.
- **(if practical)** A strong enough impact damages it and breaks it into a few physical chunks.
- **(if practical)** Those chunks can be picked up with Ability 1.

### Ability 3: Earth Pillar / Ground Spike

- Raise a pillar quickly from a targeted ground location.
- A pillar emerging under a character lifts it, damages it or knocks it back.
- A pillar under the player can be used to gain elevation.
- It obstructs movement and intercepts projectiles.
- It stays in the arena after creation.

### Training Dummy and Turret Mode

- A stationary training dummy that can take hits, shows its health and reacts to knockback. It should respawn or reset when its health reaches zero.
- A key that toggles **turret mode**: the dummy throws rocks at the player every few seconds. This lets me test walls and pillars defensively.
- No complex AI for now.

### Environment Modification (Milestone Definition)

For this milestone, "environment modification" means **only**:

- Rocks, walls and pillars that persist as physical objects.
- **(if practical)** Walls breaking into a few physical chunks.
- A simple mark where a rock was extracted, such as a decal, a darker patch or a slightly sunken tile.

**Deformable terrain (voxels, heightmap editing, mesh deformation) is NOT part of this milestone.**

### HUD and Feedback

- A simple HUD showing health, the available or selected ability, and energy if you add an energy resource. Keep resources simple.
- Clear visual feedback for: targeted ground location, valid and invalid targets, the object currently being held, charging or activation, impacts, damage, and destruction.
- Use placeholder art: basic shapes, simple materials and lightweight particles.
- Sound: add hooks for sound effects with simple placeholders. Don't depend on audio files I would have to find. Tell me where to put real sound files later.

### Controls

- You choose the control scheme. It should be easy for a beginner while still leaving room for skill (for example: hold to grab, move the mouse to position, release to throw).
- Define every control as an action in Godot's **Input Map**, so controls can be remapped.
- List all controls in the README and in a small on-screen help panel that can be toggled.

## 4. Technical Constraints

- Use Godot [4.5.1] APIs specifically. Don't use Godot 3 syntax.
- GDScript only. No C#, no external plugins or asset packs unless I approve them.
- Compatibility renderer. The game must run both as a desktop build and as a web export.
- **Performance budget for the browser:** cap the number of active physics objects (for example, a maximum number of active rocks and fragments). Old debris should disappear after a while. Don't use expensive simulations.
- The physics doesn't need to be realistic. Responsiveness and fun come first.
- Keep `.tscn` scene files simple. If a scene would be complicated, build its nodes from code instead.

## 5. Architecture

- Make abilities and magic types **data-driven and modular**, so new elements and entirely new magic systems can be added later without rewriting the core.
- The elemental system should be **one category of magic**, not the base that every magic system has to follow. Future systems may have their own resources, activation methods, targeting and rules, but they must still be able to share the same characters, physical objects and arena.
- Only these future goals should shape the architecture now:
  - Adding the other elements (fire, water, air).
  - Adding non-elemental magic systems.
  - Abilities and elemental objects interacting with each other.
  - Later multiplayer: keep game logic separate from input handling and from visuals. Don't build any networking.
- **Avoid overengineering.** No systems for progression, customization, multiple characters or networking.
- Explain the architecture briefly (structure plus reasoning) at the end of Stage 2.

## 6. Priorities

In order of importance:

1. Responsive and enjoyable player movement.
2. Satisfying, intuitive earth manipulation.
3. Meaningful physical interactions.
4. Environment modification (as defined above).
5. Emergent combat and creative ability use.
6. Clean, extensible architecture.
7. Performance on web and desktop.
8. Visual and audio polish.

## 7. Definition of Done

The milestone is complete when all of these are true:

- [ ] Movement and camera feel responsive: walk, run, jump, and rotate the camera with the mouse.
- [ ] I can pull a rock out of the ground, hold it, move it, and throw it where I'm aiming. It leaves a mark where it was extracted.
- [ ] A thrown rock damages the dummy and knocks it back. A faster (or heavier) rock knocks it back further.
- [ ] I can raise a wall where I'm aiming. It blocks me, the dummy, and thrown rocks.
- [ ] A pillar raised under the dummy launches it. A pillar raised under me lifts me up.
- [ ] In turret mode, the dummy throws rocks at me, and I can block them with a wall or pillar.
- [ ] The HUD shows health and abilities, and the help panel shows the controls.
- [ ] The reset key restores the arena completely.
- [ ] The game runs as a desktop build and as a web export in Chrome at a playable frame rate.
- [ ] **(if practical)** A strong hit breaks a wall into chunks, and I can throw those chunks.

## 8. Documentation

Provide a `README.md` with:

- How to open and run the project in Godot.
- The control list.
- How to test each ability, and how the abilities interact with the dummy, the arena and each other (following the Definition of Done).
- How to export to the web and test it locally in a browser (including how to run a local web server).
- A short overview of the project structure.

## 9. Later Goals (Do Not Implement)

Fire, water and air; advanced earth abilities; non-elemental magic systems; interactions between magic systems; counter-manipulation of other players' elements; deformable terrain; advanced AI; multiple characters; larger arenas; local and online multiplayer; progression; ability customization.

See `docs/game_design.md` for details. Do not build any of these in Milestone 1.
