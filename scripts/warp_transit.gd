class_name WarpTransit
extends Node3D
## Gate transit arrival: a streak tunnel around the camera decelerates to a stop
## behind a bright flash, with a field-of-view kick and a light shake. Presentation
## only; the authoritative jump, cooldown and arrival position are unchanged.

const TUNNEL_SHADER := preload("res://shaders/warp_tunnel.gdshader")
const NODE_NAME := "WarpTransit"
const DURATION: float = 1.1
const FOV_KICK: float = 22.0

static var _tunnel_mesh: CylinderMesh
static var _tunnel_material: ShaderMaterial

var tunnel: MeshInstance3D
var flash: MeshInstance3D
var tween: Tween


## Plays the arrival effect on the local pilot's camera, reusing its nodes.
static func play(sector: Sector) -> WarpTransit:
	if sector == null or sector.dedicated_server or not is_instance_valid(sector.player):
		return null
	var pilot := sector.player
	if SectorVisuals.effects_quality(sector) == 0 or not pilot.render_enabled or not is_instance_valid(pilot.camera):
		return null
	var transit := pilot.camera.get_node_or_null(NODE_NAME) as WarpTransit
	if transit == null:
		transit = WarpTransit.new()
		transit.name = NODE_NAME
		pilot.camera.add_child(transit)
	transit.start(pilot)
	return transit


func _ready() -> void:
	if _tunnel_mesh == null:
		_tunnel_mesh = CylinderMesh.new()
		_tunnel_mesh.top_radius = 5.0
		_tunnel_mesh.bottom_radius = 9.0
		_tunnel_mesh.height = 140.0
		_tunnel_mesh.radial_segments = 32
		_tunnel_mesh.rings = 1
		_tunnel_mesh.cap_top = false
		_tunnel_mesh.cap_bottom = false
		_tunnel_material = ShaderMaterial.new()
		_tunnel_material.shader = TUNNEL_SHADER
	tunnel = SectorVisuals.mesh(self, _tunnel_mesh, Vector3(0, 0, -60), _tunnel_material)
	tunnel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tunnel.rotation.x = -PI / 2.0 # The cylinder's +Y points ahead of the camera.
	tunnel.extra_cull_margin = 200.0
	flash = SectorVisuals.effect_mesh(self, "glow", "glow_material", Vector3(0, 0, -6), Vector3(26, 26, 1))
	flash.set_instance_shader_parameter("tint", Color(0.7, 0.88, 1.0))
	hide()


func start(pilot: Pilot) -> void:
	if tween != null and tween.is_valid():
		tween.kill()
	show()
	set_progress(0.0)
	pilot.camera.fov = minf(pilot.camera.fov + FOV_KICK, 110.0) # present_motion eases it back.
	CameraShake.add(pilot, 0.45)
	tween = create_tween()
	tween.tween_method(set_progress, 0.0, 1.0, DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(hide)


## Ends the tunnel at once and drops the field-of-view kick.
func stop() -> void:
	if tween != null and tween.is_valid():
		tween.kill()
		var pilot := get_parent().get_parent().get_parent() as Pilot # Camera, arm, pilot.
		if is_instance_valid(pilot):
			pilot.camera.fov = minf(pilot.camera.fov, Pilot.BOOST_FOV if pilot.boosting else Pilot.CHASE_FOV)
	tween = null
	hide()


func set_progress(value: float) -> void:
	tunnel.set_instance_shader_parameter("progress", value)
	var bright := pow(maxf(0.0, 1.0 - value * 3.0), 2.0)
	flash.set_instance_shader_parameter("opacity", bright)
	flash.set_instance_shader_parameter("energy", 1.0 + 3.0 * bright)
