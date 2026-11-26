@tool
class_name PhysicsLayers
extends RefCounted
## Collision layer bits shared by every system.
## Keep the names in sync with Project Settings > Layer Names > 3D Physics.

const WORLD := 1 << 0 ## Static arena geometry: floor, boundary, platforms.
const CHARACTERS := 1 << 1 ## Players and training dummies.
const STRUCTURES := 1 << 2 ## Persistent created structures (walls, pillars).
const OBJECTS := 1 << 3 ## Dynamic physical objects (rocks, fragments, debris).

## What characters collide with.
const CHARACTER_MASK := WORLD | CHARACTERS | STRUCTURES | OBJECTS
## What keeps the camera from passing through. Small moving objects are ignored on purpose.
const CAMERA_BLOCKERS := WORLD | STRUCTURES
## What the crosshair can point at.
const AIM_TARGETS := WORLD | CHARACTERS | STRUCTURES | OBJECTS
