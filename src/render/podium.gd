class_name Podium
extends Node3D
## Winner reveal: up to three large marbles on plinths, far away from the level.

const WHERE := Vector3(6000, 60, 0)

var _marbles: MultiMeshInstance3D
var _spin := 0.0
var _slots: Array[Vector3] = []
var _confetti := GPUParticles3D.new()

func build(stage: Stage, looks: PackedInt32Array, material: Material, coins: bool, coin_aspect: float) -> void:
	for c in get_children():
		if c != _confetti:
			c.queue_free()
	position = WHERE
	@warning_ignore("integer_division")
	var n := mini(looks.size() / 4, 3)
	_slots.clear()
	var plinths := [[Vector3(0, 0, 0), 1.7], [Vector3(-3.1, 0, 0.5), 1.05], [Vector3(3.1, 0, 0.5), 0.7]]
	for i in n:
		var c: Vector3 = plinths[i][0]
		var h: float = plinths[i][1]
		_part(MeshKit.rounded_cylinder(1.35, h * 0.5, 0.08, 64), stage.material("shell"), c + Vector3.UP * h * 0.5)
		var tm := TorusMesh.new()
		tm.inner_radius = 1.26; tm.outer_radius = 1.38; tm.rings = 72
		_part(tm, stage.material("rim"), c + Vector3.UP * h)
		_slots.append(c + Vector3.UP * (h + 1.05))
	_part(MeshKit.rounded_cylinder(8.5, 0.25, 0.1, 128), stage.material("floor_tri"), Vector3.DOWN * 0.25)
	var ring := TorusMesh.new()
	ring.inner_radius = 8.42; ring.outer_radius = 8.6; ring.rings = 160
	_part(ring, stage.material("glow"), Vector3.DOWN * 0.05)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = (MeshKit.coin_lods(coin_aspect) if coins else MeshKit.marble_lods())[0]
	mm.instance_count = n
	for i in n:
		var c := looks[i * 4]
		mm.set_instance_color(i, Color8(c & 0xFF, (c >> 8) & 0xFF, (c >> 16) & 0xFF, 0))
		mm.set_instance_custom_data(i, Color(looks[i * 4 + 1], (looks[i * 4 + 2] & 0xFFFF) / 65535.0, 1.0, 0.0))
	_marbles = MultiMeshInstance3D.new()
	_marbles.multimesh = mm
	_marbles.material_override = material
	add_child(_marbles)
	_setup_confetti(stage)

func _part(m: Mesh, mat: Material, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	add_child(mi)

func _setup_confetti(stage: Stage) -> void:
	if _confetti.get_parent() == null:
		add_child(_confetti)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(9, 0.5, 6)
	pm.direction = Vector3.DOWN
	pm.spread = 40.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3(0, -2.2, 0)
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.angle_min = -180.0; pm.angle_max = 180.0
	pm.angular_velocity_min = -260.0; pm.angular_velocity_max = 260.0
	pm.particle_flag_rotate_y = true
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.2
	pm.turbulence_noise_scale = 3.0
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75])
	g.colors = PackedColorArray([stage.glow_color(), stage.glow_color(true), Color(0.95, 0.93, 0.88), Color(1.0, 0.70, 0.14)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_initial_ramp = gt
	var q := QuadMesh.new()
	q.size = Vector2(0.13, 0.2)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.4
	m.metallic = 0.3
	q.material = m
	_confetti.draw_pass_1 = q
	_confetti.process_material = pm
	_confetti.amount = 420
	_confetti.lifetime = 6.0
	_confetti.preprocess = 0.0
	_confetti.position = Vector3(0, 9, 0)
	_confetti.visibility_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))
	_confetti.restart()
	_confetti.emitting = true

func _process(delta: float) -> void:
	if not visible or _marbles == null or _marbles.multimesh == null:
		return
	_spin += delta
	for i in _slots.size():
		var drop := maxf(1.0 - (_spin - 0.25 - i * 0.3) * 1.6, 0.0)
		var bob := absf(sin(maxf(_spin - 0.9 - i * 0.3, 0.0) * 7.0)) * exp(-maxf(_spin - 0.9 - i * 0.3, 0.0) * 3.0) * 0.5
		var b := Basis(Vector3.UP, _spin * 0.7 + i * 2.0) * Basis(Vector3.RIGHT, 0.45)
		if _marbles.multimesh.mesh.get_aabb().size.y < 1.0:
			b = Basis(Vector3.UP, _spin * 1.1 + i) * Basis(Vector3.RIGHT, PI * 0.5)
		_marbles.multimesh.set_instance_transform(i, Transform3D(b, _slots[i] + Vector3.UP * (drop * drop * 12.0 + bob)))

func reveal() -> void:
	_spin = 0.0
