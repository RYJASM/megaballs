class_name Stage
extends Node3D
## A look: sky, sun, fog, post-processing and the material set every level is dressed in.

const THEMES := {
	"studio": {
		"title": "Atelier", "sky": "studio", "sky_energy": 1.0, "sun": Color(1.0, 0.93, 0.82), "sun_energy": 1.5,
		"sun_dir": Vector3(-52, -38, 0), "fog": Color(0.42, 0.37, 0.32), "fog_density": 0.0011, "ambient": 0.9, "exposure": 1.0, "grade": [1.08, 1.14], "glow_amount": 0.55, "sky_peak": 1.7,
		"glow": Color(1.0, 0.62, 0.18), "glow2": Color(1.0, 0.86, 0.55),
		"floor": ["oak_veneer_01", 0.16, Color(0.95, 0.82, 0.66), 0.0, 0.9], "shell": ["rosewood_veneer1", 0.2, Color(0.72, 0.55, 0.45), 0.0, 0.7],
		"ground": ["dark_wood", 0.035, Color(0.42, 0.36, 0.32), 0.0, 0.55],
		"rim": [Color(0.93, 0.66, 0.30), 1.0, 0.24], "peg": [Color(0.95, 0.72, 0.36), 1.0, 0.16],
		"hazard": [Color(0.62, 0.045, 0.03), 0.0, 0.22], "accent": [Color(0.07, 0.16, 0.15), 0.0, 0.3], "roller": [Color(0.90, 0.88, 0.84), 1.0, 0.22], "strut": [Color(0.17, 0.13, 0.10), 0.8, 0.38]},
	"neon": {
		"title": "Neon Harbour", "sky": "neon", "sky_energy": 0.55, "sun": Color(0.62, 0.74, 1.0), "sun_energy": 0.75,
		"sun_dir": Vector3(-58, 40, 0), "fog": Color(0.05, 0.07, 0.13), "fog_density": 0.0020, "ambient": 0.95, "exposure": 1.25, "grade": [1.10, 1.12], "glow_amount": 0.38, "sky_peak": 1.3,
		"glow": Color(0.05, 0.85, 1.0), "glow2": Color(1.0, 0.10, 0.45),
		"floor": ["brushed_concrete", 0.12, Color(0.30, 0.32, 0.37), 0.15, 0.45], "shell": ["metal_plate", 0.16, Color(0.24, 0.26, 0.31), 0.7, 0.55],
		"ground": ["granite_tile", 0.03, Color(0.10, 0.11, 0.14), 0.2, 0.18],
		"rim": [Color(0.05, 0.85, 1.0), 0.0, 0.4, 3.2], "peg": [Color(0.82, 0.86, 0.92), 1.0, 0.10],
		"hazard": [Color(0.95, 0.05, 0.30), 0.0, 0.25, 0.7], "accent": [Color(0.10, 0.12, 0.17), 0.9, 0.3], "roller": [Color(0.55, 0.58, 0.65), 1.0, 0.25], "strut": [Color(0.20, 0.23, 0.28), 0.9, 0.32]},
	"sunset": {
		"title": "Skyline", "sky": "sunset", "sky_energy": 0.72, "sun": Color(1.0, 0.70, 0.42), "sun_energy": 2.3,
		"sun_dir": Vector3(-24, 145, 0), "fog": Color(0.46, 0.38, 0.46), "fog_density": 0.0005, "ambient": 0.9, "exposure": 0.95, "grade": [1.20, 1.38], "glow_amount": 0.38, "sky_peak": 0.95,
		"glow": Color(1.0, 0.45, 0.16), "glow2": Color(0.25, 0.80, 0.95),
		"floor": ["marble_01", 0.11, Color(0.66, 0.58, 0.53), 0.0, 0.35], "shell": ["granite_tile", 0.14, Color(0.46, 0.43, 0.44), 0.0, 0.5],
		"ground": ["marble_01", 0.01, Color(0.16, 0.22, 0.28), 0.1, 0.10],
		"rim": [Color(1.0, 0.77, 0.42), 1.0, 0.2], "peg": [Color(0.98, 0.78, 0.50), 1.0, 0.14],
		"hazard": [Color(0.05, 0.22, 0.34), 0.0, 0.2], "accent": [Color(0.74, 0.18, 0.08), 0.0, 0.28], "roller": [Color(0.86, 0.80, 0.74), 1.0, 0.2], "strut": [Color(0.62, 0.52, 0.45), 0.85, 0.34]},
}

var theme_id := ""
var theme := {}
var env := Environment.new()
var attrs := CameraAttributesPractical.new()
var sun := DirectionalLight3D.new()
var sky_texture: Texture2D
var _mats := {}
var _env_node := WorldEnvironment.new()

func _ready() -> void:
	_env_node.environment = env
	_env_node.camera_attributes = attrs
	add_child(_env_node)
	add_child(sun)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 170.0
	sun.light_angular_distance = 0.6
	sun.shadow_blur = 1.2
	sun.shadow_normal_bias = 1.2
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_white = 8.0
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.4
	env.glow_enabled = true
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.adjustment_enabled = true
	env.fog_enabled = true
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.0
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	attrs.dof_blur_amount = 0.09

func apply(id: String) -> void:
	theme_id = id if THEMES.has(id) else "studio"
	theme = THEMES[theme_id]
	_mats.clear()
	sky_texture = load("res://assets/hdri/%s.hdr" % theme.sky)
	var pano := ShaderMaterial.new()
	pano.shader = load("res://src/render/sky.gdshader")
	pano.set_shader_parameter("panorama", sky_texture)
	pano.set_shader_parameter("energy", theme.sky_energy)
	pano.set_shader_parameter("peak", theme.sky_peak)
	var sky := Sky.new()
	sky.sky_material = pano
	sky.radiance_size = Sky.RADIANCE_SIZE_512
	env.sky = sky
	env.ambient_light_energy = theme.ambient
	env.tonemap_exposure = theme.exposure
	env.glow_intensity = theme.glow_amount
	env.adjustment_contrast = theme.grade[0]
	env.adjustment_saturation = theme.grade[1]
	env.fog_light_color = theme.fog
	env.fog_density = theme.fog_density
	sun.light_color = theme.sun
	sun.light_energy = theme.sun_energy
	sun.rotation_degrees = theme.sun_dir

func apply_quality(q: Dictionary) -> void:
	env.ssr_enabled = q.ssr
	env.ssr_max_steps = 48
	env.ssil_enabled = q.ssil
	env.ssao_enabled = q.ssao
	env.volumetric_fog_enabled = q.volumetrics
	env.volumetric_fog_density = 0.0035
	env.volumetric_fog_albedo = Color(0.9, 0.9, 0.95)
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_ambient_inject = 0.6
	sun.directional_shadow_max_distance = q.shadow_dist

func set_focus(distance: float, strength: float) -> void:
	var on := strength > 0.01
	attrs.dof_blur_far_enabled = on
	attrs.dof_blur_near_enabled = on
	attrs.dof_blur_far_distance = distance * 1.25 + 1.0
	attrs.dof_blur_far_transition = distance * 1.6 + 2.0
	attrs.dof_blur_near_distance = distance * 0.62
	attrs.dof_blur_near_transition = distance * 0.42
	attrs.dof_blur_amount = 0.09 * strength

func glow_color(second := false) -> Color:
	return theme.glow2 if second else theme.glow

## Material for a named slot: floor, shell, ground, rim, peg, hazard, accent, roller, bumper, gate, boost, glow...
func material(slot: String) -> Material:
	if _mats.has(slot):
		return _mats[slot]
	if slot == "ground":
		_mats[slot] = _ground_material()
		return _mats[slot]
	if slot == "floor_tri" or slot == "bed":   # same finish as the floor, projected instead of UV mapped
		var tri := material("floor" if slot == "floor_tri" else "shell").duplicate() as StandardMaterial3D
		tri.uv1_triplanar = true
		tri.uv1_world_triplanar = true
		_mats[slot] = tri
		return tri
	var m := StandardMaterial3D.new()
	var raw: Variant = theme.get(slot)
	var def: Array = raw if raw is Array else []
	if def.size() > 0 and def[0] is String:
		var tex: String = def[0]
		m.albedo_texture = load("res://assets/tex/%s_albedo.jpg" % tex)
		m.albedo_color = def[2]
		m.normal_enabled = true
		m.normal_texture = load("res://assets/tex/%s_normal.jpg" % tex)
		m.normal_scale = 0.7
		var arm: Texture2D = load("res://assets/tex/%s_arm.jpg" % tex)
		m.ao_enabled = true
		m.ao_texture = arm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness_texture = arm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.roughness = def[4]
		m.metallic = def[3]
		m.uv1_scale = Vector3.ONE * float(def[1])
		if slot != "floor":
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
		if slot == "floor" or slot == "shell":
			m.clearcoat_enabled = true
			m.clearcoat = 0.35
			m.clearcoat_roughness = 0.18
	elif def.size() > 0:
		m.albedo_color = def[0]
		m.metallic = def[1]
		m.roughness = def[2]
		if def[1] < 0.5:
			m.clearcoat_enabled = true
			m.clearcoat_roughness = 0.06
		if def.size() > 3:
			m.emission_enabled = true
			m.emission = def[0]
			m.emission_energy_multiplier = def[3]
	else:
		match slot:
			"bumper":
				m.albedo_color = Color(0.90, 0.88, 0.83)
				m.roughness = 0.2
				m.clearcoat_enabled = true
				m.clearcoat_roughness = 0.05
			"lamp":
				m.albedo_color = Color.BLACK
				m.emission_enabled = true
				m.emission = Color(1.0, 0.86, 0.62)
				m.emission_energy_multiplier = 3.0
			"void":                              # the unlit inside of something
				m.albedo_color = Color(0.006, 0.006, 0.008)
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
			"glow", "glow2":
				m.albedo_color = Color.BLACK
				m.emission_enabled = true
				m.emission = theme.glow if slot == "glow" else theme.glow2
				m.emission_energy_multiplier = 3.5
			"gate":
				m.albedo_color = Color(0.09, 0.095, 0.11)
				m.metallic = 0.85
				m.roughness = 0.32
			"glass":
				m.albedo_color = Color(0.8, 0.9, 1.0, 0.06)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.roughness = 0.03
				m.metallic = 0.2
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
			"felt":
				m.albedo_texture = load("res://assets/tex/velour_velvet_albedo.jpg")
				m.normal_enabled = true
				m.normal_texture = load("res://assets/tex/velour_velvet_normal.jpg")
				m.albedo_color = Color(0.20, 0.30, 0.28)
				m.roughness = 0.95
				m.uv1_triplanar = true
				m.uv1_world_triplanar = true
				m.uv1_scale = Vector3.ONE * 0.2
	_mats[slot] = m
	return m

func _ground_material() -> ShaderMaterial:
	var d: Array = theme.ground
	var m := ShaderMaterial.new()
	m.shader = load("res://src/render/ground.gdshader")
	for k: String in ["albedo", "normal", "arm"]:
		m.set_shader_parameter(k + "_tex", load("res://assets/tex/%s_%s.jpg" % [d[0], k]))
	m.set_shader_parameter("env_map", sky_texture)
	m.set_shader_parameter("env_energy", theme.sky_energy)
	m.set_shader_parameter("peak", theme.sky_peak)
	m.set_shader_parameter("uv_scale", d[1])
	m.set_shader_parameter("tint", d[2])
	m.set_shader_parameter("metal", d[3])
	m.set_shader_parameter("rough", d[4])
	return m
