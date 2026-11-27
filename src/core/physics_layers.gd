@tool
class_name PhysicsLayers
extends RefCounted
## Collision layer bits shared by every system.
## Keep the names in sync with Project Settings > Layer Names > 3D Physics.

const WORLD := 1 << 0 ## The terrain: floor, cliffs, platform, columns...
const CHARACTERS := 1 << 1 ## Players and training dummies.
const STRUCTURES := 1 << 2 ## Persistent created structures (walls, pillars).
const OBJECTS := 1 << 3 ## Dynamic physical objects (rocks, broken-off pieces, debris).
const BOUNDARY := 1 << 4 ## Invisible walls at the edge of the playable area.

## What characters collide with.
const CHARACTER_MASK := WORLD | CHARACTERS | STRUCTURES | OBJECTS | BOUNDARY
## What physical objects collide with.
const OBJECT_MASK := WORLD | CHARACTERS | STRUCTURES | OBJECTS | BOUNDARY
## What keeps the camera from passing through. Small moving objects are ignored on purpose.
const CAMERA_BLOCKERS := WORLD | STRUCTURES | BOUNDARY
## What the crosshair can point at. The boundary is left out so the cliffs behind it can be
## targeted.
const AIM_TARGETS := WORLD | CHARACTERS | STRUCTURES | OBJECTS
