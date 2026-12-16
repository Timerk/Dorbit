class_name BayService
extends OmniLight3D
## Short-range ion bounce on the working deck. The hull's actual exhaust
## supplies the colour, and moving beyond the freight lane leaves it behind.


func _ready() -> void:
	omni_range = 4.5
	omni_attenuation = 1.25
	light_specular = 0.36
	light_volumetric_fog_energy = 0.0


func present(spool: float, ship: Vector3, ion: Color) -> void:
	global_position = Sector.STATION_POSITION + Vector3(ship.x, BayDeparture.PAD.y + 0.65, ship.z + 2.5)
	light_color = ion
	light_energy = (0.32 + 2.2 * spool) * (1.0 - smoothstep(-10.0, -5.0, ship.x))
	visible = light_energy > 0.0
