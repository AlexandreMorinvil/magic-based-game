class_name ElementalMagic
extends MagicSystem
## Elemental manipulation: the wielder commands one element (an ElementDefinition: earth now,
## fire, water and air later) and spends energy, which regenerates over time. Each ability is
## triggered by the logical button named in its data.

@export var element: ElementDefinition

@export_group("Energy")
@export var max_energy := 100.0
## Energy regained per second.
@export var energy_regen := 22.0
## Seconds after spending before energy starts coming back.
@export var regen_delay := 0.6

var energy := 100.0
var _regen_wait := 0.0


func _ready() -> void:
	energy = max_energy
	if element == null:
		push_warning("%s has no element assigned." % get_path())
		return
	for ability_definition in element.abilities:
		if ability_definition != null:
			abilities.append(ability_definition.create_ability(self))


func tick(intent: CharacterIntent, delta: float) -> void:
	if _regen_wait > 0.0:
		_regen_wait -= delta
	else:
		energy = minf(energy + energy_regen * delta, max_energy)
	for ability in abilities:
		ability.tick(intent, delta)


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
