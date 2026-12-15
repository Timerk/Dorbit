class_name ShipFinish
extends RefCounted
## Surface and drive treatments for the authored hulls. Keep these out of the
## gameplay catalog and apply the same paint in flight and in the hangar.

enum Drive { SLOT, TURBINE, NEEDLE, REACTOR }

const DRIVES := {
	"liberator": Drive.SLOT, "piranha": Drive.SLOT,
	"nostromo": Drive.TURBINE, "bigboy": Drive.TURBINE,
	"leonov": Drive.TURBINE, "goliath": Drive.TURBINE,
	"phoenix": Drive.NEEDLE, "spearhead": Drive.NEEDLE,
	"vengeance": Drive.NEEDLE, "yamato": Drive.NEEDLE,
	"aegis": Drive.REACTOR, "defcom": Drive.REACTOR,
}


static func apply_to(hull: Node3D, model: String) -> void:
	var drive: Drive = DRIVES[model]
	var dark_wings := model in ["nostromo", "spearhead"]
	var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	# Keep overrides alive until all child rendering instances are released,
	# including hulls measured and freed before their first draw.
	var coatings: Array[Material] = []
	hull.set_meta("_coatings", coatings)
	for part: MeshInstance3D in hull.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(index) as BaseMaterial3D
			if source == null:
				continue
			var label := source.resource_name
			var painted := label.ends_with(" enamel") or label in ["Blue grey armor", "Muted green grey armor"]
			var silver := label == "Satin silver armor"
			var wing_trim := dark_wings and label == "Brushed titanium"
			var graphite := model == "nostromo" and label == "Graphite nose armor"
			if not painted and not silver and label != "Gunmetal" and not wing_trim and not graphite:
				continue
			# Shallow copies retain the three atlas textures, normal detail and
			# per-panel variation. Never tint the imported material or the lights.
			var surface := source.duplicate() as BaseMaterial3D
			# Let the baked cavities break up direct sun and chase fill as well
			# as ambient light. Keep the recessed seams out of the paint sheen.
			surface.ao_light_affect = 0.48 if painted else 0.32
			if painted:
				# Rich blue on the slotted airframes, matte pod jackets on the
				# needle drives and deeper polished enamel on the green hulls.
				match drive:
					Drive.SLOT:
						surface.albedo_color = Color("abcfff")
						surface.roughness *= 0.95
						surface.clearcoat = 0.16
						surface.clearcoat_roughness = 0.43
					Drive.TURBINE:
						# Ballast has a broad pressure shell. Keep the blue
						# visible right across its crown under the aft fill.
						if model == "bigboy":
							surface.albedo_color = Color("82b5ff")
							surface.clearcoat = 0.19
							surface.clearcoat_roughness = 0.35
						else:
							surface.albedo_color = Color("bbc6d6")
					Drive.NEEDLE:
						surface.albedo_color = Color("ffcece") if label == "Phoenix red enamel" else Color("c6d9db")
						surface.metallic_specular *= 0.6
					Drive.REACTOR:
						surface.albedo_color = Color("baffdb")
						surface.roughness *= 0.84
			elif silver:
				# Separate Longspan's ivory ceramic from the blue steel of
				# Farreach's fork. Leave the gold identification strips intact.
				match model:
					"goliath":
						surface.albedo_color = Color("ffe9c3")
						surface.metallic *= 0.35
						surface.metallic_specular *= 0.62
					"leonov":
						surface.albedo_color = Color("abcdf0")
						surface.roughness *= 0.9
					_:
						surface.albedo_color = Color("f3e7d6") if drive == Drive.TURBINE else Color("dcecff")
			elif wing_trim or graphite:
				# Crosswind's graphite extends to the wing tips. Give the
				# leading edges more diffuse response against a dark sky.
				surface.metallic *= 0.68
				surface.roughness *= 0.90
			elif model == "spearhead":
				# Parallax uses gunmetal for the wing skins themselves.
				surface.albedo_color = Color("e1efff")
				surface.metallic *= 0.74
			else:
				surface.albedo_color = Color("a6b3be") if drive == Drive.TURBINE else Color("c3d1db")
			if compatibility:
				# Keep the highlights off white under the direct sun and aft fill.
				surface.metallic_specular *= 0.65
				surface.metallic *= 0.8
				surface.roughness = source.roughness
			coatings.append(surface)
			part.set_surface_override_material(index, surface)
