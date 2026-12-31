class_name Llama
extends Node3D
## Placeholder mascot built from primitives: white llama, red bandana, goggles, TNT.
## Replace with the approved Crazy Llama art once the file is available.
var head := Node3D.new()
var arm := Node3D.new()
var t := 0.0
var _body := MeshInstance3D.new()

func _init() -> void:
	const FUR := Color(0.98, 0.96, 0.92)
	const RED := Color(0.88, 0.12, 0.14)
	const BROWN := Color(0.45, 0.28, 0.16)
	var f := Forge.new()
	f.ball(Vector3(0, 0.95, 0), Vector3(1.05, 1.15, 0.9), FUR)
	for i in 10: f.ball(Vector3(cos(i * 0.628) * 0.45, 0.75 + (i % 3) * 0.22, sin(i * 0.628) * 0.38), Vector3(0.42, 0.42, 0.42), FUR.darkened(0.03 * (i % 2)))
	for s in [1, -1]:
		f.cyl(Vector3(s * 0.26, 0.25, 0), Vector3(0.28, 0.5, 0.28), FUR).ball(Vector3(s * 0.26, 0.06, 0.08), Vector3(0.34, 0.2, 0.44), BROWN)
	f.cyl(Vector3(0.6, 0.95, 0.15), Vector3(0.24, 0.6, 0.24), FUR, Vector3(-30, 0, 35)).ball(Vector3(0.72, 0.7, 0.32), Vector3(0.3, 0.28, 0.3), BROWN)
	f.cyl(Vector3(0, 1.62, 0.08), Vector3(0.52, 0.7, 0.5), FUR)
	f.torus(Vector3(0, 1.42, 0.08), Vector3(0.86, 0.9, 0.82), RED).cone(Vector3(0, 1.2, 0.42), Vector3(0.62, 0.5, 0.14), RED, Vector3(195, 0, 0))
	for p in [Vector3(0.12, 1.28, 0.49), Vector3(-0.1, 1.3, 0.49), Vector3(0, 1.16, 0.47)]: f.ball(p, Vector3(0.07, 0.07, 0.04), Color.WHITE)
	_body.mesh = f.build()
	add_child(_body)
	var h := Forge.new()
	h.ball(Vector3(0, 0.2, 0.05), Vector3(0.78, 0.74, 0.76), FUR).ball(Vector3(0, 0.08, 0.42), Vector3(0.46, 0.38, 0.5), FUR.darkened(0.05))
	h.ball(Vector3(0.07, 0.17, 0.65), Vector3(0.06, 0.05, 0.05), BROWN).ball(Vector3(-0.07, 0.17, 0.65), Vector3(0.06, 0.05, 0.05), BROWN)
	h.ball(Vector3(0.03, -0.02, 0.6), Vector3(0.3, 0.1, 0.12), Color(0.4, 0.08, 0.1), Vector3(0, 0, 12)).box(Vector3(0.05, 0.02, 0.65), Vector3(0.16, 0.05, 0.03), Color.WHITE, Vector3(0, 0, 12))
	for i in 7: h.ball(Vector3(-0.2 + (i % 3) * 0.2, 0.58 + (i % 2) * 0.09, 0.1 - (i / 3) * 0.13), Vector3(0.32, 0.32, 0.32), FUR)
	for s in [1, -1]:
		h.ball(Vector3(s * 0.32, 0.68, -0.05), Vector3(0.18, 0.56, 0.14), FUR, Vector3(0, 0, -s * 18)).ball(Vector3(s * 0.33, 0.68, 0.0), Vector3(0.1, 0.4, 0.1), Color(1, 0.7, 0.72), Vector3(0, 0, -s * 18))
		h.cyl(Vector3(s * 0.19, 0.32, 0.37), Vector3(0.36, 0.14, 0.36), Color(0.25, 0.25, 0.3), Vector3(82, 0, 0)).cyl(Vector3(s * 0.19, 0.325, 0.43), Vector3(0.28, 0.06, 0.28), Color(0.55, 0.85, 1.0), Vector3(82, 0, 0))
		h.ball(Vector3(s * 0.17, 0.32, 0.46), Vector3(0.12, 0.14, 0.05), Color.BLACK).box(Vector3(s * 0.19, 0.53, 0.42), Vector3(0.3, 0.07, 0.08), Color(0.35, 0.22, 0.14), Vector3(0, 0, s * 22))
	h.add("ring", Vector3(0, 0.32, 0.04), Vector3(0.84, 0.9, 0.8), Color(0.3, 0.18, 0.1))
	var hm := MeshInstance3D.new()
	hm.mesh = h.build()
	head.add_child(hm)
	head.position = Vector3(0, 1.88, 0.08)
	add_child(head)
	var a := Forge.new()
	a.cyl(Vector3(0, 0.3, 0), Vector3(0.24, 0.62, 0.24), FUR).ball(Vector3(0, 0.62, 0), Vector3(0.32, 0.3, 0.32), BROWN)
	var am := MeshInstance3D.new()
	am.mesh = a.build()
	arm.add_child(am)
	var tnt := MeshInstance3D.new()
	tnt.mesh = ItemModels.mesh(3)
	tnt.scale = Vector3.ONE * 1.25
	tnt.position = Vector3(0, 0.95, 0.05)
	tnt.rotation_degrees = Vector3(0, 0, 80)
	arm.add_child(tnt)
	arm.position = Vector3(-0.48, 1.15, 0.1)
	add_child(arm)

func _process(dt: float) -> void:
	t += dt
	head.rotation = Vector3(sin(t * 2.1) * 0.06, sin(t * 0.9) * 0.18, sin(t * 1.7) * 0.08)
	arm.rotation = Vector3(-0.15 + sin(t * 3.0) * 0.16, 0, 0.45 + sin(t * 3.0) * 0.1)
	_body.scale = Vector3(1 - sin(t * 3) * 0.015, 1 + sin(t * 3) * 0.02, 1)
