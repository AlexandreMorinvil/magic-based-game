@tool
class_name Surface
extends RefCounted
## Tags physics bodies with what they are made of, so magic can ask questions like
## "can a rock be pulled out of this?" without knowing how the arena was built.

const META_MATERIAL := &"surface_material"
const META_EXTRACTABLE := &"surface_extractable"

## Material kinds. More will come with other elements (wood...).
const EARTH := &"earth"
const WATER := &"water"


static func tag(body: Object, material: StringName, extractable: bool = false) -> void:
	body.set_meta(META_MATERIAL, material)
	body.set_meta(META_EXTRACTABLE, extractable)


static func material_of(body: Object) -> StringName:
	if body == null or not body.has_meta(META_MATERIAL):
		return &""
	return body.get_meta(META_MATERIAL)


## True if material (e.g. a rock) can be pulled out of this body's surface.
static func is_extractable(body: Object) -> bool:
	return body != null and body.get_meta(META_EXTRACTABLE, false)
