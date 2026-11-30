class_name ElementalMagic
extends MagicSystem
## Elemental manipulation: the wielder commands one element at a time (an ElementDefinition: earth
## or water now, fire and air later) and spends energy, which regenerates over time. Each ability
## is triggered by the logical button named in its data. A wielder of several elements switches
## between them (CharacterIntent.switch_element_pressed: Tab by default): what the element in hand
## was doing stops, and the next element's abilities take over. Each element's abilities are made
## once and kept, so switching back finds them as they were left (the earth's chunk size...).
## Energy and mastery are shared by all the elements.

## The element wielded at the start.
@export var element: ElementDefinition
## The elements the wielder can switch between, in order (the starting one is added if missing).
@export var elements: Array[ElementDefinition] = []

@export_group("Energy")
@export var max_energy := 100.0
## Energy regained per second.
@export var energy_regen := 22.0
## Seconds after spending before energy starts coming back.
@export var regen_delay := 0.6

var energy := 100.0
var _regen_wait := 0.0
## The abilities made for each element so far, by element id.
var _abilities_by_element: Dictionary[StringName, Array] = {}


func _ready() -> void:
	energy = max_energy
	if element == null and not elements.is_empty():
		element = elements[0]
	if element == null:
		push_warning("%s has no element assigned." % get_path())
		return
	if not elements.has(element):
		elements.push_front(element)
	_wield(element)


func tick(intent: CharacterIntent, delta: float) -> void:
	if intent.switch_element_pressed:
		switch_element()
	if _regen_wait > 0.0:
		_regen_wait -= delta
	else:
		energy = minf(energy + energy_regen * delta, max_energy)
	for ability in abilities:
		ability.tick(intent, delta)


## Switches to the next element in `elements` (back to the first after the last). False if there
## is no other element.
func switch_element() -> bool:
	var next := get_next_element()
	if next == null:
		return false
	set_element(next)
	return true


## The element a switch would change to, or null if there is no other.
func get_next_element() -> ElementDefinition:
	if elements.size() < 2 or element == null:
		return null
	return elements[(elements.find(element) + 1) % elements.size()]


## Wields `next`: what the abilities in hand were doing stops (a held rock is dropped, held water
## let go), and `next`'s abilities take over.
func set_element(next: ElementDefinition) -> void:
	if next == null or next == element:
		return
	for ability in abilities:
		ability.cancel()
	_wield(next)


func can_pay(cost: float) -> bool:
	return energy >= cost


func pay(cost: float) -> bool:
	if energy < cost:
		return false
	if cost > 0.0:
		energy -= cost
		_regen_wait = regen_delay
	return true


func cancel_all(restore: bool) -> void:
	super(restore)
	if restore:
		energy = max_energy
		_regen_wait = 0.0


func get_display_name() -> String:
	return element.display_name if element != null else "Elemental"


func get_resource_bars() -> Array[Dictionary]:
	var bar_color := element.color if element != null else Color.WHITE
	return [{"name": "Energy", "value": energy, "max": max_energy, "color": bar_color}]


func get_switch_hint() -> String:
	var next := get_next_element()
	return "{switch} %s" % next.display_name if next != null else ""


## Makes `next` the element in hand, making its abilities the first time.
func _wield(next: ElementDefinition) -> void:
	element = next
	if not _abilities_by_element.has(next.id):
		var made: Array[Ability] = []
		for ability_definition in next.abilities:
			if ability_definition != null:
				made.append(ability_definition.create_ability(self))
		_abilities_by_element[next.id] = made
	abilities.assign(_abilities_by_element[next.id])
	abilities_changed.emit()
