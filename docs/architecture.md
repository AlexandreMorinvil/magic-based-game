# Architecture

How the code is organised and why. It covers what exists after Milestone 1, Stage 2.
The long-term design is in [`game_design.md`](game_design.md).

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
  World's `effect_requested` channel (`&"impact"`, `&"rock_extracted"`...). Deleting `Vfx` or
  `TargetMarker` changes nothing in the game. Sound hooks will plug into the same channel in Stage 3.

## Magic

```
MagicSystem (abstract)            ElementalMagic                     ElementDefinition (data: earth.tres)
  tick(intent) / cancel_all()  ◀──  energy that regenerates    ◀────   name, colour, abilities[]
  can_pay() / pay()                 abilities from its element               │
  HUD / marker / animation queries                                          ▼
                                                              AbilityDefinition (data: rock_manipulation.tres)
Ability (abstract, runtime, one per caster)  ◀─ create_ability() ─  trigger button + all tuning values
  tick(intent) / cancel() / hint / target preview / focus point
    └── RockManipulationAbility
```

- **`MagicSystem`** is the contract every kind of magic follows. It knows nothing about elements
  or energy. It runs once per tick after the character moves, spends its own resource through
  `can_pay()` / `pay()`, and answers generic questions so the HUD, target marker and body
  animation can present any kind of magic: resource bars, abilities with their buttons, hint
  text, target preview, charge progress, and where the hands should reach.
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

## Shared physical vocabulary

What lets abilities, objects and, later, different kinds of magic interact without pairwise rules:

- **`PhysicalObject`** (a `RigidBody3D`): anything magic can hold, move and throw. Rocks now;
  wall chunks in Stage 3; ice and debris later.
  - *Holding:* the holder gives it a target point and it pushes itself there with a **limited
    force**, so heavy objects follow more slowly. Anyone can grab a free object, which is how a
    thrown rock can be caught or re-thrown.
  - *Impacts:* damage and knockback come from momentum (mass × closing speed), so heavier or
    faster objects hit harder. They are delivered as a `Hit`.
  - *Lifetime:* objects can *emerge* from a surface before becoming physical, *dissolve*, and
    disappear after resting a long time.
- **`Hit`**: damage, impulse (kg·m/s), contact point, source and tags. Anything with
  `receive_hit()` can be hurt: characters now, walls in Stage 3. Receivers turn the impulse into
  motion with their own mass.
- **`Surface`** tags what static bodies are made of: the arena floor and platform are extractable
  earth.
- **`World`** owns the arena, the characters and everything created during play. It spawns objects
  with **per-kind limits** (20 rocks, 30 marks, 30 fragments: the oldest disappears first, never
  one being held). It runs the arena reset and the presentation event channel.

## Rules followed

- Game logic doesn't read input or depend on presentation. Presentation never changes game state.
- Physics runs at 60 Hz with physics interpolation. Anything moved per rendered frame (camera,
  target marker, effects) has interpolation turned off.
- Collision layers are named in `PhysicsLayers` and in Project Settings: world, characters,
  structures, objects.
- Scenes stay small: scripts build their own parts, and the arena and bodies also build in the
  editor (`@tool`).
- Deliberately not built: networking, progression, customisation, multiple playable characters,
  and a general event bus (the World's channel is enough).
