class_name StationMarkings
extends RefCounted
## Stencilled identity, berth numbers and hazard stripes on the Twin Tidal
## Docks. One mesh, one draw, no collision. The table is written by
## place_markings.py in the art archive, which seats each mark on a real face.

const SHEET := preload("res://assets/sector/surfaces/markings.png")
const SHADER := preload("res://shaders/station_markings.gdshader")
# Linear paint colours.
const BLUE := Color(0.010, 0.040, 0.135)
const OCHRE := Color(0.72, 0.27, 0.018)
const WHITE := Color(0.62, 0.60, 0.55)
const INK := Color(0.030, 0.034, 0.040)
## Pixel regions on the 2048 x 1024 sheet.
const REGIONS := {
	"01": Rect2(0, 0, 512, 512), "02": Rect2(512, 0, 512, 512),
	"crest": Rect2(1024, 0, 512, 512), "berth": Rect2(1536, 0, 512, 512),
	"DORBIT": Rect2(0, 512, 512, 128), "OUTPOST": Rect2(512, 512, 768, 128), "TIDAL": Rect2(1280, 512, 768, 128),
	"freight": Rect2(0, 640, 1024, 64), "registry": Rect2(1024, 640, 1024, 64),
	"B1": Rect2(0, 704, 256, 128), "B2": Rect2(256, 704, 256, 128), "B3": Rect2(512, 704, 256, 128), "B4": Rect2(768, 704, 256, 128),
	"arrows": Rect2(1024, 704, 512, 128), "hazard": Rect2(0, 834, 2048, 60), "plate": Rect2(0, 898, 512, 124),
	"L04": Rect2(512, 896, 256, 128), "L08": Rect2(768, 896, 256, 128), "service": Rect2(1536, 896, 512, 128),
}
## Region, centre and normal in the docks' source units, size, paint.
const MARKS := [
	["01", Vector3(-89.40, 131.40, 23.56), Vector3(0.0000, 0.1481, 0.9890), Vector2(20, 20), BLUE],
	["DORBIT", Vector3(-98.00, 101.00, 27.87), Vector3(0.0000, 0.1481, 0.9890), Vector2(20, 5), BLUE],
	["crest", Vector3(-125.00, 80.00, 31.02), Vector3(0.0000, 0.1481, 0.9890), Vector2(14, 14), OCHRE],
	["01", Vector3(-107.40, 127.40, -55.92), Vector3(0.0000, 0.1481, -0.9890), Vector2(20, 20), BLUE],
	["DORBIT", Vector3(-100.00, 101.00, -59.87), Vector3(0.0000, 0.1481, -0.9890), Vector2(20, 5), BLUE],
	["crest", Vector3(-117.00, 82.00, -62.72), Vector3(0.0000, 0.1481, -0.9890), Vector2(14, 14), OCHRE],
	["02", Vector3(129.20, 170.60, 28.83), Vector3(0.0000, 0.0842, 0.9964), Vector2(27, 27), BLUE],
	["DORBIT", Vector3(131.00, 145.00, 30.75), Vector3(0.0000, 0.0842, 0.9964), Vector2(27, 6.75), BLUE],
	["crest", Vector3(143.00, 105.00, 34.13), Vector3(0.0000, 0.0842, 0.9964), Vector2(18.9, 18.9), OCHRE],
	["02", Vector3(127.20, 170.60, -60.83), Vector3(0.0000, 0.0842, -0.9964), Vector2(27, 27), BLUE],
	["DORBIT", Vector3(129.00, 145.00, -62.75), Vector3(0.0000, 0.0842, -0.9964), Vector2(27, 6.75), BLUE],
	["crest", Vector3(101.20, 105.00, -66.13), Vector3(0.0000, 0.0842, -0.9964), Vector2(18.9, 18.9), OCHRE],
	["01", Vector3(68.14, 140.00, -16.00), Vector3(0.9938, -0.1110, -0.0000), Vector2(19, 19), BLUE],
	["01", Vector3(-136.43, 140.00, -16.00), Vector3(-0.9623, 0.2720, 0.0000), Vector2(19, 19), BLUE],
	["02", Vector3(172.53, 262.00, -16.00), Vector3(0.9787, 0.2053, 0.0000), Vector2(26, 26), BLUE],
	["02", Vector3(79.77, 262.00, -16.00), Vector3(-0.9938, 0.1110, 0.0000), Vector2(26, 26), BLUE],
	["plate", Vector3(-96.15, 74.00, 31.92), Vector3(0.0000, 0.1481, 0.9890), Vector2(6, 1.5), INK],
	["plate", Vector3(-96.15, 74.00, -63.92), Vector3(0.0000, 0.1481, -0.9890), Vector2(6, 1.5), INK],
	["plate", Vector3(-91.04, 122.00, 24.73), Vector3(0.0000, 0.1481, 0.9890), Vector2(6, 1.5), INK],
	["plate", Vector3(-91.04, 122.00, -57.65), Vector3(0.0000, 0.1481, -0.9890), Vector2(6, 1.5), INK],
	["plate", Vector3(-85.72, 172.00, 17.55), Vector3(-0.0000, 0.1481, 0.9890), Vector2(6, 1.5), INK],
	["plate", Vector3(-85.72, 172.00, -49.24), Vector3(0.0000, 0.1481, -0.9890), Vector2(6, 1.5), INK],
	["plate", Vector3(138.64, 130.00, 32.02), Vector3(0.0000, 0.0842, 0.9964), Vector2(6, 1.5), INK],
	["plate", Vector3(138.64, 130.00, -64.02), Vector3(0.0000, 0.0842, -0.9964), Vector2(6, 1.5), INK],
	["plate", Vector3(134.96, 205.00, 25.68), Vector3(0.0000, 0.0842, 0.9964), Vector2(6, 1.5), INK],
	["plate", Vector3(134.96, 205.00, -58.79), Vector3(0.0000, 0.0842, -0.9965), Vector2(6, 1.5), INK],
	["plate", Vector3(130.29, 300.00, 17.66), Vector3(0.0000, 0.0842, 0.9964), Vector2(6, 1.5), INK],
	["plate", Vector3(130.29, 300.00, -49.66), Vector3(0.0000, 0.0842, -0.9964), Vector2(6, 1.5), INK],
	["OUTPOST", Vector3(-19.00, -58.20, 832.00), Vector3(0.0000, 0.0000, 1.0000), Vector2(54, 9), WHITE],
	["TIDAL", Vector3(-78.00, -57.60, 832.00), Vector3(0.0000, 0.0000, 1.0000), Vector2(40, 6.7), WHITE],
	["TIDAL", Vector3(78.00, -57.60, 832.00), Vector3(0.0000, 0.0000, 1.0000), Vector2(40, 6.7), WHITE],
	["registry", Vector3(-141.00, -67.00, 843.50), Vector3(0.0000, 0.0000, 1.0000), Vector2(22, 1.4), WHITE],
	["registry", Vector3(141.00, -67.00, 843.50), Vector3(0.0000, 0.0000, 1.0000), Vector2(22, 1.4), WHITE],
	["TIDAL", Vector3(-86.00, -76.50, 734.89), Vector3(0.0000, 0.0000, -1.0000), Vector2(36, 6), WHITE],
	["OUTPOST", Vector3(-14.00, -76.50, 734.89), Vector3(0.0000, 0.0000, -1.0000), Vector2(36, 6), WHITE],
	["TIDAL", Vector3(58.00, -76.50, 734.89), Vector3(0.0000, 0.0000, -1.0000), Vector2(36, 6), WHITE],
	["OUTPOST", Vector3(-151.00, 5.50, 296.00), Vector3(-1.0000, 0.0000, 0.0000), Vector2(40, 6.7), WHITE],
	["TIDAL", Vector3(-152.00, 5.50, 384.00), Vector3(-1.0000, 0.0000, 0.0000), Vector2(40, 6.7), WHITE],
	["OUTPOST", Vector3(-148.00, 5.50, 504.00), Vector3(-1.0000, 0.0000, 0.0000), Vector2(40, 6.7), WHITE],
	["berth", Vector3(-80.50, 0.11, 785.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(34, 34), OCHRE],
	["B1", Vector3(-80.50, 0.11, 809.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(16, 8), WHITE],
	["berth", Vector3(-34.50, 0.11, 785.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(34, 34), OCHRE],
	["B2", Vector3(-34.50, 0.11, 809.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(16, 8), WHITE],
	["berth", Vector3(34.50, 0.11, 785.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(34, 34), OCHRE],
	["B3", Vector3(34.50, 0.11, 809.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(16, 8), WHITE],
	["berth", Vector3(80.50, 0.11, 785.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(34, 34), OCHRE],
	["B4", Vector3(80.50, 0.11, 809.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(16, 8), WHITE],
	["hazard", Vector3(-86.00, 0.11, 748.40), Vector3(0.0000, 1.0000, 0.0000), Vector2(43, 1.4), OCHRE],
	["hazard", Vector3(-43.00, 0.11, 748.40), Vector3(0.0000, 1.0000, 0.0000), Vector2(43, 1.4), OCHRE],
	["hazard", Vector3(0.00, 0.11, 748.40), Vector3(0.0000, 1.0000, 0.0000), Vector2(43, 1.4), OCHRE],
	["hazard", Vector3(43.00, 0.11, 748.40), Vector3(0.0000, 1.0000, 0.0000), Vector2(43, 1.4), OCHRE],
	["hazard", Vector3(86.00, 0.11, 748.40), Vector3(0.0000, 1.0000, 0.0000), Vector2(43, 1.4), OCHRE],
	["freight", Vector3(-39.00, 0.03, 130.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(36, 2.25), WHITE],
	["arrows", Vector3(-39.00, 0.03, 164.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(14, 3.5), OCHRE],
	["freight", Vector3(-39.00, 0.03, 250.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(36, 2.25), WHITE],
	["arrows", Vector3(-39.00, 0.03, 284.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(14, 3.5), OCHRE],
	["freight", Vector3(-39.00, 0.03, 370.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(36, 2.25), WHITE],
	["arrows", Vector3(-39.00, 0.03, 404.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(14, 3.5), OCHRE],
	["freight", Vector3(-39.00, 0.03, 490.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(36, 2.25), WHITE],
	["arrows", Vector3(-39.00, 0.03, 524.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(14, 3.5), OCHRE],
	["freight", Vector3(-39.00, 0.03, 610.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(36, 2.25), WHITE],
	["arrows", Vector3(-39.00, 0.03, 644.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(14, 3.5), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 150.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 228.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 306.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 384.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 462.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 540.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 618.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["hazard", Vector3(-11.00, 0.03, 696.00), Vector3(0.0000, 1.0000, 0.0000), Vector2(60, 1.9), OCHRE],
	["L08", Vector3(-67.15, 25.00, 612.00), Vector3(1.0000, 0.0000, 0.0000), Vector2(5, 2.4), WHITE],
]


static func build() -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for mark: Array in MARKS:
		var normal: Vector3 = mark[2]
		var up := Vector3.UP
		if normal.y > 0.9:
			# Floors read from the launch lane; lane text runs along it.
			up = Vector3.FORWARD
			if mark[0] in ["freight", "arrows"] or (mark[0] == "hazard" and mark[1].z < 740.0):
				up = Vector3.RIGHT
		var right := up.cross(normal).normalized()
		up = normal.cross(right)
		var region: Rect2 = REGIONS[mark[0]]
		var size: Vector2 = mark[3]
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			surface.set_color(mark[4])
			surface.set_normal(normal)
			surface.set_uv((region.position + region.size * corner) / Vector2(2048, 1024))
			surface.add_vertex(mark[1] + normal * 0.04 + right * (corner.x - 0.5) * size.x + up * (0.5 - corner.y) * size.y)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("sheet", SHEET)
	SurfaceKit.apply(material)
	var paint := MeshInstance3D.new()
	paint.name = "Markings"
	paint.mesh = surface.commit()
	paint.material_override = material
	paint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return paint
