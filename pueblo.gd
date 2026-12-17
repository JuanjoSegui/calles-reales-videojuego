extends Node3D
## Levanta un pueblo en 3D con lo que deja preparar.py en datos/: calles y casas de OpenStreetMap, foto aérea y relieve.
## En Japón, además, los edificios reales de PLATEAU con sus fachadas.
##
##   Jugar:     godot --path . -- --pueblo=alcala          (o peniscola, kioto, shibuya, gion)
##   Capturas:  godot --path . -- --pueblo=alcala --capturas --salida=/ruta/absoluta
##   Probar:    godot --headless --path . -- --pueblo=alcala --probar

const Jugador := preload("res://jugador.gd")
const Minimapa := preload("res://minimapa.gd")
const CREDITO := "© colaboradores de OpenStreetMap  ·  PNOA y relieve © Instituto Geográfico Nacional"
# teclas para grabar de un tirón, sin salir del juego
const SITIOS := {KEY_1: "kioto", KEY_2: "gion", KEY_3: "shibuya", KEY_4: "peniscola", KEY_5: "alcala"}
const NOMBRES := {"kioto": "Kioto, Higashiyama", "gion": "Kioto, Gion", "shibuya": "Tokio, Shibuya", "peniscola": "Peñíscola", "alcala": "Alcalá del Júcar"}
static var _elegido := ""
static var _claqueta_ms := -1
var _aviso: Label
var _aviso_queda := 0.0
# desde dónde se mira cada pueblo en las vistas generales: punto, giro (grados, 0 = desde el sur), altura de cámara y distancia
const VISTAS := {
	"alcala": {"x": 10.0, "z": 10.0, "giro": 62.0, "elevacion": 27.0, "distancia": 640.0},
	"peniscola": {"x": 90.0, "z": 60.0, "giro": -52.0, "elevacion": 27.0, "distancia": 650.0, "pie": [-62.0, -88.0]},
	"kioto": {"x": -40.0, "z": -40.0, "giro": -62.0, "elevacion": 29.0, "distancia": 640.0, "cerca": [-245.0, -275.0, 215.0, 26.0, -118.0], "pie_mira": [-223.0, -245.0, 24.0]},
	"shibuya": {"x": -20.0, "z": 70.0, "giro": 32.0, "elevacion": 33.0, "distancia": 620.0, "cerca": [-55.0, 165.0, 285.0, 29.0, 58.0], "pie_mira": [-140.0, 158.0, 28.0]},
	"gion": {"x": -10.0, "z": 40.0, "giro": -38.0, "elevacion": 31.0, "distancia": 650.0, "cerca": [-35.0, 175.0, 235.0, 30.0, -32.0], "pie_desde": [-75.0, 190.0], "pie_mira": [-56.0, 82.0, 5.0]},
}

var clave := "alcala"
var d: Dictionary
var rel: Dictionary
var alturas: PackedFloat32Array
var W := 0.0
var F := 0.0

var suelo: MeshInstance3D
var faldon: MeshInstance3D
var paredes: MeshInstance3D
var tejados: MeshInstance3D
var huellas: MeshInstance3D
var calles: MeshInstance3D
var puentes: MeshInstance3D
var murallas: MeshInstance3D
var agua: MeshInstance3D
var mar: MeshInstance3D
var extras: Node3D
var reales: Node3D                  # edificios de PLATEAU; null si el sitio no los tiene
var caras_reales := PackedVector3Array()
var entorno: Environment
var mat_suelo_foto: StandardMaterial3D
var mat_suelo_liso: StandardMaterial3D
var mat_suelo_plano: StandardMaterial3D
var mat_tejado_foto: StandardMaterial3D
var mat_tejado_liso: StandardMaterial3D
var mat_calle: StandardMaterial3D
var mat_calle_viva: StandardMaterial3D

var jugador: CharacterBody3D
var marcador: Label
var minimapa: Control
var recogidos := 0
var tiempo := 0.0
var ganado := false
var objetos: Array[Node3D] = []


func _ready() -> void:
	var capturas := false
	var probar := false
	var salida := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pueblo="):
			clave = a.get_slice("=", 1)
		elif a.begins_with("--salida="):
			salida = a.get_slice("=", 1)
		elif a == "--capturas":
			capturas = true
		elif a == "--probar":
			probar = true
	if not _elegido.is_empty():
		clave = _elegido

	var texto := FileAccess.get_file_as_string("res://datos/%s.json" % clave)
	if texto.is_empty():
		printerr("No encuentro datos/%s.json. Ejecuta antes: python3 preparar.py %s" % [clave, clave])
		get_tree().quit(1)
		return
	d = JSON.parse_string(texto)
	rel = d["relieve"]
	alturas = PackedFloat32Array(rel["h"])
	W = d["ancho"]
	F = d["fondo"]

	_materiales()
	_luz_y_cielo()
	_crear_suelo()
	_crear_edificios()
	if d.has("reales"):
		_crear_reales()
	_crear_calles()
	_crear_murallas()
	_crear_agua()
	extras = Node3D.new()
	add_child(extras)
	_crear_objetivos()

	if capturas:
		set_process(false)
		await _capturar(salida)
		get_tree().quit()
	else:
		_crear_juego()
		if probar:
			await _probar()


func altura(x: float, z: float) -> float:
	var nx := int(rel["nx"])
	var nz := int(rel["nz"])
	var fx := clampf((x - float(rel["x0"])) / float(rel["dx"]), 0.0, nx - 1.001)
	var fz := clampf((z - float(rel["z0"])) / float(rel["dz"]), 0.0, nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var u := fx - i
	var v := fz - j
	var norte := lerpf(alturas[j * nx + i], alturas[j * nx + i + 1], u)
	var sur := lerpf(alturas[(j + 1) * nx + i], alturas[(j + 1) * nx + i + 1], u)
	return lerpf(norte, sur, v)


func _uv_foto(x: float, z: float) -> Vector2:
	return Vector2((x + W / 2) / W, (z + F / 2) / F)


func _color_plano(color: Color, sin_luz := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if sin_luz:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _materiales() -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://datos/%s.jpg" % clave))
	img.generate_mipmaps()
	mat_suelo_foto = StandardMaterial3D.new()
	mat_suelo_foto.albedo_texture = ImageTexture.create_from_image(img)
	mat_suelo_foto.roughness = 1.0
	mat_suelo_foto.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat_tejado_foto = mat_suelo_foto.duplicate()
	mat_tejado_foto.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_suelo_liso = StandardMaterial3D.new()
	mat_suelo_liso.vertex_color_use_as_albedo = true
	mat_suelo_liso.vertex_color_is_srgb = true
	mat_suelo_liso.roughness = 1.0
	mat_suelo_plano = _color_plano(Color("#171D29"), true)
	mat_tejado_liso = _color_plano(Color("#C4775A"))
	mat_calle = _color_plano(Color("#8B8780"))
	mat_calle_viva = _color_plano(Color("#5CC8FF"), true)


func _luz_y_cielo() -> void:
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-46, 40 if clave == "alcala" else -70, 0)
	sol.light_energy = 0.9
	sol.light_color = Color("#FFF1D6")
	sol.shadow_enabled = true
	sol.directional_shadow_max_distance = 1500.0
	add_child(sol)
	var material_cielo := ProceduralSkyMaterial.new()
	material_cielo.sky_top_color = Color("#5D8FCB")
	material_cielo.sky_horizon_color = Color("#CFE0EE")
	material_cielo.ground_horizon_color = Color("#CFE0EE")
	material_cielo.ground_bottom_color = Color("#9FB3C4")
	var cielo := Sky.new()
	cielo.sky_material = material_cielo
	entorno = Environment.new()
	entorno.background_mode = Environment.BG_SKY
	entorno.background_color = Color("#10141D")
	entorno.sky = cielo
	entorno.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	entorno.ambient_light_color = Color("#FFF4E2")
	entorno.ambient_light_energy = 0.5
	entorno.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	entorno.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var mundo := WorldEnvironment.new()
	mundo.environment = entorno
	add_child(mundo)


func _malla(st: SurfaceTool, material: Material) -> MeshInstance3D:
	var nodo := MeshInstance3D.new()
	var malla := st.commit()
	if malla.get_surface_count() > 0:
		malla.surface_set_material(0, material)
		nodo.mesh = malla
	add_child(nodo)
	return nodo


func _crear_suelo() -> void:
	var paso := 2.5
	var cx := int(ceil(W / paso)) + 1
	var cz := int(ceil(F / paso)) + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in cz:
		var z := minf(-F / 2 + j * paso, F / 2)
		for i in cx:
			var x := minf(-W / 2 + i * paso, W / 2)
			var y := altura(x, z)
			var normal := Vector3(altura(x - 2, z) - altura(x + 2, z), 4.0, altura(x, z - 2) - altura(x, z + 2)).normalized()
			var color := Color("#E9E2D0").lerp(Color("#B5A383"), clampf((1.0 - normal.y) * 2.5, 0.0, 1.0))
			if y + float(d["cota_minima"]) < 0.6:
				color = Color("#4F97AB")
			st.set_normal(normal)
			st.set_color(color)
			st.set_uv(_uv_foto(x, z))
			st.add_vertex(Vector3(x, y, z))
	for j in cz - 1:
		for i in cx - 1:
			var a := j * cx + i
			for k in [a, a + 1, a + cx, a + 1, a + cx + 1, a + cx]:
				st.add_index(k)
	suelo = _malla(st, mat_suelo_foto)

	# los cuatro costados, para que se vea como una maqueta
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var esquinas := [Vector2(-W / 2, -F / 2), Vector2(W / 2, -F / 2), Vector2(W / 2, F / 2), Vector2(-W / 2, F / 2)]
	for lado in 4:
		var p: Vector2 = esquinas[lado]
		var q: Vector2 = esquinas[(lado + 1) % 4]
		var fuera := Vector2(q.y - p.y, p.x - q.x).normalized()
		var trozos := 120
		for t in trozos:
			var m := p.lerp(q, t / float(trozos))
			var n := p.lerp(q, (t + 1) / float(trozos))
			var mt := Vector3(m.x, altura(m.x, m.y), m.y)
			var nt := Vector3(n.x, altura(n.x, n.y), n.y)
			var mb := Vector3(m.x, -35, m.y)
			var nb := Vector3(n.x, -35, n.y)
			for vertice in [nt, mt, mb, nt, mb, nb]:
				st.set_normal(Vector3(fuera.x, 0, fuera.y))
				st.add_vertex(vertice)
	faldon = _malla(st, _color_plano(Color("#9C8A6D")))


func _material_paredes() -> ShaderMaterial:
	var sombreador := Shader.new()
	sombreador.code = """
shader_type spatial;
void fragment() {
	vec2 celda = vec2(2.7, 3.0);
	vec2 f = fract(UV / celda) * celda;
	float ventana = step(0.95, f.x) * step(f.x, 1.85) * step(0.95, f.y) * step(f.y, 2.25);
	ventana *= step(0.7, UV.x) * step(UV.x, UV2.x - 0.7) * step(UV.y, UV2.y - 1.2);
	vec3 base = pow(COLOR.rgb, vec3(2.2)) * mix(1.0, 0.72, clamp(UV.y / max(UV2.y, 1.0), 0.0, 1.0));
	ALBEDO = mix(base, vec3(0.05, 0.06, 0.08), ventana);
	ROUGHNESS = mix(1.0, 0.3, ventana);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sombreador
	return m


func _crear_edificios() -> void:
	var muros := SurfaceTool.new()
	muros.begin(Mesh.PRIMITIVE_TRIANGLES)
	var techo := SurfaceTool.new()
	techo.begin(Mesh.PRIMITIVE_TRIANGLES)
	var planta := SurfaceTool.new()
	planta.begin(Mesh.PRIMITIVE_TRIANGLES)
	var azar := RandomNumberGenerator.new()
	azar.seed = 8
	for edificio: Dictionary in d["edificios"]:
		var p := PackedVector2Array()
		for q: Array in edificio["p"]:
			p.append(Vector2(q[0], q[1]))
		# todos en el mismo sentido (horario visto desde arriba) para que las paredes miren hacia fuera
		var giro_total := 0.0
		for k in p.size():
			giro_total += p[k].cross(p[(k + 1) % p.size()])
		if giro_total < 0:
			p.reverse()
		var minimo := INF
		var maximo := -INF
		var centro := Vector2.ZERO
		for v in p:
			var y := altura(v.x, v.y)
			minimo = minf(minimo, y)
			maximo = maxf(maximo, y)
			centro += v / p.size()
		var base := minimo - 1.0
		var alto := maxf(altura(centro.x, centro.y) + float(edificio["h"]), maximo + 3.0)
		var tono := Color(String(d["pared"])) * azar.randf_range(0.86, 1.04)
		tono.a = 1.0
		for k in p.size():
			var a := p[k]
			var b := p[(k + 1) % p.size()]
			var largo := a.distance_to(b)
			if largo < 0.05:
				continue
			var fuera := Vector2(b.y - a.y, a.x - b.x) / largo
			var esquinas := [
				[Vector3(b.x, alto, b.y), Vector2(largo, 0)], [Vector3(a.x, alto, a.y), Vector2(0, 0)],
				[Vector3(a.x, base, a.y), Vector2(0, alto - base)], [Vector3(b.x, alto, b.y), Vector2(largo, 0)],
				[Vector3(a.x, base, a.y), Vector2(0, alto - base)], [Vector3(b.x, base, b.y), Vector2(largo, alto - base)]]
			for e: Array in esquinas:
				muros.set_normal(Vector3(fuera.x, 0, fuera.y))
				muros.set_color(tono)
				muros.set_uv(e[1])
				muros.set_uv2(Vector2(largo, alto - base))
				muros.add_vertex(e[0])
		var triangulos := Geometry2D.triangulate_polygon(p)
		for t in triangulos:
			var v := p[t]
			techo.set_normal(Vector3.UP)
			techo.set_uv(_uv_foto(v.x, v.y))
			techo.add_vertex(Vector3(v.x, alto, v.y))
			planta.set_normal(Vector3.UP)
			planta.add_vertex(Vector3(v.x, altura(v.x, v.y) + 0.9, v.y))
	paredes = _malla(muros, _material_paredes())
	tejados = _malla(techo, mat_tejado_foto)
	var mat_huella := _color_plano(Color("#F2B968"), true)
	mat_huella.no_depth_test = true
	mat_huella.render_priority = 2
	mat_huella.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_huella.albedo_color.a = 0.92
	huellas = _malla(planta, mat_huella)


func _crear_reales() -> void:
	# formato de edificios.bin: ver japon.py
	var f := FileAccess.open("res://datos/" + String(d["reales"]), FileAccess.READ)
	if f == null:
		printerr("Faltan los edificios de PLATEAU. Ejecuta: python3 preparar.py %s" % clave)
		return
	reales = Node3D.new()
	add_child(reales)
	var sin_foto := _color_plano(Color("#CFCBC2"))
	var materiales := {}
	f.seek(4)
	for g in f.get_32():
		var nombre := f.get_buffer(f.get_16()).get_string_from_utf8()
		var vertices := PackedVector3Array()
		var normales := PackedVector3Array()
		var uvs := PackedVector2Array()
		for k in f.get_32():
			var n := f.get_16()
			var xyz := f.get_buffer(n * 12).to_float32_array()
			var uv := PackedFloat32Array()
			if not nombre.is_empty():
				uv = f.get_buffer(n * 8).to_float32_array()
			var pts := PackedVector3Array()
			var normal := Vector3.ZERO
			for q in n:
				pts.append(Vector3(xyz[q * 3], xyz[q * 3 + 1], xyz[q * 3 + 2]))
			for q in n:
				var a := pts[q] - pts[0]
				var b := pts[(q + 1) % n] - pts[0]
				normal += a.cross(b)
			if normal.length_squared() < 1e-10:
				continue
			normal = normal.normalized()
			# se triangula sobre el plano del propio polígono
			var eje_u := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
			var eje_v := normal.cross(eje_u)
			var plano := PackedVector2Array()
			for q in n:
				var rel_p := pts[q] - pts[0]
				plano.append(Vector2(rel_p.dot(eje_u), rel_p.dot(eje_v)))
			var indices := Geometry2D.triangulate_polygon(plano)
			for t in range(0, indices.size(), 3):
				var tri := [indices[t], indices[t + 1], indices[t + 2]]
				# Godot pinta la cara desde la que el triángulo se ve en sentido horario
				if (pts[tri[1]] - pts[tri[0]]).cross(pts[tri[2]] - pts[tri[0]]).dot(normal) > 0:
					tri = [tri[0], tri[2], tri[1]]
				for q: int in tri:
					vertices.append(pts[q])
					normales.append(normal)
					if not nombre.is_empty():
						uvs.append(Vector2(uv[q * 2], 1.0 - uv[q * 2 + 1]))
		if vertices.is_empty():
			continue
		caras_reales.append_array(vertices)
		var tablas := []
		tablas.resize(Mesh.ARRAY_MAX)
		tablas[Mesh.ARRAY_VERTEX] = vertices
		tablas[Mesh.ARRAY_NORMAL] = normales
		var material := sin_foto
		if not nombre.is_empty():
			tablas[Mesh.ARRAY_TEX_UV] = uvs
			if not materiales.has(nombre):
				var img := Image.load_from_file(ProjectSettings.globalize_path("res://datos/%s/tex/%s" % [clave, nombre]))
				if img == null or img.is_empty():
					materiales[nombre] = sin_foto
				else:
					img.generate_mipmaps()
					var m := StandardMaterial3D.new()
					m.albedo_texture = ImageTexture.create_from_image(img)
					m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # la foto ya trae su luz
					m.cull_mode = BaseMaterial3D.CULL_DISABLED
					m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					materiales[nombre] = m
			material = materiales[nombre]
		var malla := ArrayMesh.new()
		malla.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tablas)
		malla.surface_set_material(0, material)
		var nodo := MeshInstance3D.new()
		nodo.mesh = malla
		reales.add_child(nodo)


func _crear_calles() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tableros := SurfaceTool.new()
	tableros.begin(Mesh.PRIMITIVE_TRIANGLES)
	for calle: Dictionary in d["calles"]:
		var crudos: Array = calle["p"]
		var p := PackedVector2Array()
		for k in crudos.size() - 1:
			var a := Vector2(crudos[k][0], crudos[k][1])
			var b := Vector2(crudos[k + 1][0], crudos[k + 1][1])
			var pasos := maxi(1, int(ceil(a.distance_to(b) / 2.0)))
			for s in pasos:
				p.append(a.lerp(b, s / float(pasos)))
		p.append(Vector2(crudos[-1][0], crudos[-1][1]))
		var puente: bool = calle["puente"]
		var medio: float = float(calle["w"]) / 2 + (0.6 if puente else 0.0)
		var y0 := altura(p[0].x, p[0].y)
		var y1 := altura(p[-1].x, p[-1].y)
		var destino := tableros if puente else st
		for k in p.size() - 1:
			var a := p[k]
			var b := p[k + 1]
			if absf(a.x) > W / 2 or absf(a.y) > F / 2:
				continue
			var lado := (b - a).normalized().orthogonal() * medio
			var ya := lerpf(y0, y1, k / float(p.size() - 1)) + 0.5 if puente else altura(a.x, a.y) + 0.45
			var yb := lerpf(y0, y1, (k + 1) / float(p.size() - 1)) + 0.5 if puente else altura(b.x, b.y) + 0.45
			var v1 := Vector3(a.x + lado.x, ya, a.y + lado.y)
			var v2 := Vector3(a.x - lado.x, ya, a.y - lado.y)
			var v3 := Vector3(b.x + lado.x, yb, b.y + lado.y)
			var v4 := Vector3(b.x - lado.x, yb, b.y - lado.y)
			for vertice in [v1, v2, v3, v2, v4, v3]:
				destino.set_normal(Vector3.UP)
				destino.add_vertex(vertice)
	calles = _malla(st, mat_calle)
	puentes = _malla(tableros, _color_plano(Color("#B9AB93")))


func _crear_murallas() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tramo: Array in d["murallas"]:
		for k in tramo.size() - 1:
			var a := Vector2(tramo[k][0], tramo[k][1])
			var b := Vector2(tramo[k + 1][0], tramo[k + 1][1])
			var trozos := maxi(1, int(ceil(a.distance_to(b) / 3.0)))
			for t in trozos:
				var m := a.lerp(b, t / float(trozos))
				var n := a.lerp(b, (t + 1) / float(trozos))
				var fuera := (n - m).normalized().orthogonal()
				var ym := altura(m.x, m.y)
				var yn := altura(n.x, n.y)
				var mt := Vector3(m.x, ym + 5.5, m.y)
				var nt := Vector3(n.x, yn + 5.5, n.y)
				var mb := Vector3(m.x, ym - 1.5, m.y)
				var nb := Vector3(n.x, yn - 1.5, n.y)
				for vertice in [nt, mt, mb, nt, mb, nb]:
					st.set_normal(Vector3(fuera.x, 0, fuera.y))
					st.add_vertex(vertice)
	murallas = _malla(st, _color_plano(Color("#CBB994")))


func _crear_agua() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lamina: Array in d["agua"]:
		var p := PackedVector2Array()
		for q: Array in lamina:
			p.append(Vector2(q[0], q[1]))
		for t in Geometry2D.triangulate_polygon(p):
			var v := p[t]
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(v.x, altura(v.x, v.y) + 0.7, v.y))
	agua = _malla(st, _color_plano(Color("#4F97AB")))
	mar = MeshInstance3D.new()
	if float(d["cota_minima"]) < 1.0:
		var plano := PlaneMesh.new()
		plano.size = Vector2(16000, 16000)
		plano.material = _color_plano(Color("#1F6E72"))
		mar.mesh = plano
		mar.position.y = -0.4
	add_child(mar)


func _crear_objetivos() -> void:
	var oro := StandardMaterial3D.new()
	oro.albedo_color = Color("#FFC531")
	oro.emission_enabled = true
	oro.emission = Color("#FFB000")
	oro.emission_energy_multiplier = 1.6
	for punto: Array in d["objetos"]:
		var aro := TorusMesh.new()
		aro.inner_radius = 0.55
		aro.outer_radius = 1.0
		aro.material = oro
		var nodo := MeshInstance3D.new()
		nodo.mesh = aro
		nodo.rotation.x = PI / 2
		var giro := Node3D.new()
		giro.position = Vector3(punto[0], altura(punto[0], punto[1]) + 1.8, punto[1])
		giro.add_child(nodo)
		extras.add_child(giro)
		objetos.append(giro)
	var luz := StandardMaterial3D.new()
	luz.albedo_color = Color(1.0, 0.45, 0.2, 0.38)
	luz.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	luz.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	luz.cull_mode = BaseMaterial3D.CULL_DISABLED
	var columna := CylinderMesh.new()
	columna.top_radius = 2.2
	columna.bottom_radius = 2.2
	columna.height = 160.0
	columna.material = luz
	var haz := MeshInstance3D.new()
	haz.mesh = columna
	haz.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: Array = d["meta"]
	haz.position = Vector3(m[0], altura(m[0], m[1]) + 80, m[1])
	extras.add_child(haz)


# ── el juego ─────────────────────────────────────────────────────────────────

func _solido(nodo: MeshInstance3D) -> void:
	if nodo.mesh == null:
		return
	var forma: ConcavePolygonShape3D = nodo.mesh.create_trimesh_shape()
	forma.backface_collision = true
	var colision := CollisionShape3D.new()
	colision.shape = forma
	var cuerpo := StaticBody3D.new()
	cuerpo.add_child(colision)
	add_child(cuerpo)


func _crear_juego() -> void:
	calles.visible = false
	huellas.visible = false
	agua.visible = false
	paredes.visible = reales == null
	tejados.visible = reales == null
	var solidos: Array[MeshInstance3D] = [suelo, puentes, murallas]
	if reales == null:
		solidos.append_array([paredes, tejados])
	else:
		var forma := ConcavePolygonShape3D.new()
		forma.backface_collision = true
		forma.set_faces(caras_reales)
		var colision := CollisionShape3D.new()
		colision.shape = forma
		var cuerpo := StaticBody3D.new()
		cuerpo.add_child(colision)
		add_child(cuerpo)
	for nodo in solidos:
		_solido(nodo)
	jugador = Jugador.new()
	var i: Array = d["inicio"]
	var m: Array = d["meta"]
	jugador.position = Vector3(i[0], altura(i[0], i[1]) + 2.0, i[1])
	jugador.giro = atan2(float(i[0]) - float(m[0]), float(i[1]) - float(m[1]))
	add_child(jugador)
	var capa := CanvasLayer.new()
	add_child(capa)
	marcador = _texto(capa, 26, Control.PRESET_TOP_LEFT)
	var credito := _texto(capa, 12, Control.PRESET_BOTTOM_RIGHT)
	credito.text = d.get("credito", CREDITO)
	_aviso = Label.new()
	_aviso.add_theme_font_size_override("font_size", 40)
	_aviso.add_theme_constant_override("outline_size", 12)
	_aviso.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	capa.add_child(_aviso)
	_aviso.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_aviso.offset_top = 70
	if d.has("bbox"):
		minimapa = Minimapa.new()
		minimapa.montar(self)
		capa.add_child(minimapa)


# ── teclas de grabación ──────────────────────────────────────────────────────

func _unhandled_input(evento: InputEvent) -> void:
	if jugador == null or not (evento is InputEventKey) or not evento.pressed or evento.echo:
		return
	var tecla: Key = evento.physical_keycode
	if SITIOS.has(tecla):
		_ir_a(SITIOS[tecla])
	elif tecla == KEY_V:
		jugador.volar(not jugador.volando)
		apuntar("dron" if jugador.volando else "a pie")
	elif tecla == KEY_B:
		if reales == null:
			avisar("Aquí no hay edificios de verdad que poner")
		else:
			reales.visible = not reales.visible
			paredes.visible = not reales.visible
			tejados.visible = not reales.visible
			avisar("Con los datos de Japón" if reales.visible else "Solo con OpenStreetMap")
			apuntar("edificios reales" if reales.visible else "cajas")
	elif tecla == KEY_C:
		apuntar("cara")
	elif tecla == KEY_K:
		_claqueta()


func avisar(texto: String) -> void:
	_aviso.text = texto
	_aviso_queda = 2.8


func apuntar(que: String) -> void:
	# deja escrito cuándo ha pasado cada cosa, contado desde la claqueta, para montar después
	var carpeta := ProjectSettings.globalize_path("res://").path_join("grabacion")
	DirAccess.make_dir_recursive_absolute(carpeta)
	var ruta := carpeta.path_join("registro.txt")
	var f := FileAccess.open(ruta, FileAccess.READ_WRITE) if FileAccess.file_exists(ruta) else FileAccess.open(ruta, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	var desde := "  --:--" if _claqueta_ms < 0 else "%4d:%05.2f" % [(Time.get_ticks_msec() - _claqueta_ms) / 60000, fmod((Time.get_ticks_msec() - _claqueta_ms) / 1000.0, 60.0)]
	f.store_line("%s  %s  %s  %s" % [Time.get_datetime_string_from_system(false, true), desde, clave, que])


func _ir_a(destino: String) -> void:
	if destino == clave:
		return
	_elegido = destino
	apuntar("sitio " + destino)
	var capa := CanvasLayer.new()
	capa.layer = 10
	add_child(capa)
	var fondo := ColorRect.new()
	fondo.color = Color("#1B2327")
	capa.add_child(fondo)
	fondo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var letrero := Label.new()
	letrero.text = NOMBRES[destino]
	letrero.add_theme_font_size_override("font_size", 64)
	letrero.add_theme_color_override("font_color", Color("#E4ECEA"))
	letrero.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letrero.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fondo.add_child(letrero)
	letrero.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for k in 3:
		await get_tree().process_frame
	get_tree().reload_current_scene()


func _claqueta() -> void:
	# un fogonazo y un pitido: lo ven la grabación de pantalla y lo oye la cámara, y con eso se sincronizan
	_claqueta_ms = Time.get_ticks_msec()
	apuntar("claqueta")
	var capa := CanvasLayer.new()
	capa.layer = 10
	add_child(capa)
	var blanco := ColorRect.new()
	blanco.color = Color.WHITE
	capa.add_child(blanco)
	blanco.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var onda := AudioStreamWAV.new()
	onda.format = AudioStreamWAV.FORMAT_16_BITS
	onda.mix_rate = 48000
	var pcm := PackedByteArray()
	pcm.resize(48000 * 2 * 35 / 100)
	for k in pcm.size() / 2:
		pcm.encode_s16(k * 2, int(sin(k * TAU * 1000.0 / 48000.0) * 26000))
	onda.data = pcm
	var pito := AudioStreamPlayer.new()
	pito.stream = onda
	capa.add_child(pito)
	pito.play()
	await get_tree().create_timer(0.2).timeout
	blanco.visible = false
	await get_tree().create_timer(0.5).timeout
	capa.queue_free()


func _texto(capa: CanvasLayer, tamano: int, sitio: Control.LayoutPreset) -> Label:
	var t := Label.new()
	t.add_theme_font_size_override("font_size", tamano)
	t.add_theme_constant_override("outline_size", maxi(4, tamano / 4))
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	capa.add_child(t)
	t.set_anchors_and_offsets_preset(sitio, Control.PRESET_MODE_MINSIZE, tamano)
	if sitio == Control.PRESET_BOTTOM_RIGHT:
		t.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		t.grow_vertical = Control.GROW_DIRECTION_BEGIN
	return t


func _process(delta: float) -> void:
	if jugador == null:
		return
	if Input.is_physical_key_pressed(KEY_R):
		get_tree().reload_current_scene()
		return
	if _aviso_queda > 0.0:
		_aviso_queda -= delta
		if _aviso_queda <= 0.0:
			_aviso.text = ""
	var pos := jugador.global_position
	for k in range(objetos.size() - 1, -1, -1):
		var o := objetos[k]
		o.rotate_y(delta * 2.0)
		if not jugador.volando and o.global_position.distance_to(pos + Vector3.UP) < 2.6:
			o.queue_free()
			objetos.remove_at(k)
			recogidos += 1
	var m: Array = d["meta"]
	if not ganado and not jugador.volando and objetos.is_empty() and Vector2(pos.x - m[0], pos.z - m[1]).length() < 7.0:
		ganado = true
	if not ganado:
		tiempo += delta
	var reloj := "%02d:%02d" % [int(tiempo) / 60, int(tiempo) % 60]
	if ganado:
		marcador.text = "¡Has llegado a %s en %s!   R para repetir" % [d.get("meta_nombre", "el castillo"), reloj]
	elif objetos.is_empty():
		marcador.text = "%s   5/5   Ahora ve a la luz naranja   %s" % [d["nombre"], reloj]
	else:
		marcador.text = "%s   %d/5 aros   %s" % [d["nombre"], recogidos, reloj]
	if not jugador.volando and (pos.y < -60 or absf(pos.x) > W / 2 or absf(pos.z) > F / 2):
		var i: Array = d["inicio"]
		jugador.global_position = Vector3(i[0], altura(i[0], i[1]) + 2.0, i[1])
		jugador.velocity = Vector3.ZERO


# ── prueba automática, sin ventana ───────────────────────────────────────────

func _esperar(fotogramas: int) -> void:
	for k in fotogramas:
		await get_tree().physics_frame


func _tecla(codigo: Key, pulsada: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = codigo
	e.keycode = codigo
	e.pressed = pulsada
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _probar() -> void:
	await _esperar(180)
	var p := jugador.global_position
	var sobre := p.y - altura(p.x, p.z)
	print("cae y se queda en el suelo: ", jugador.is_on_floor(), "  (a %.1f m del terreno)" % sobre)
	print("minimapa: ", minimapa.calle_aqui(), "  ", minimapa.url_street_view())
	_tecla(KEY_M, true)
	await _esperar(5)
	_tecla(KEY_M, false)
	print("la M abre el mapa: ", minimapa.grande)
	minimapa.grande = false
	var antes := jugador.global_position
	_tecla(KEY_W, true)
	await _esperar(90)
	_tecla(KEY_W, false)
	print("anda con la W: %.1f m" % Vector2(jugador.global_position.x - antes.x, jugador.global_position.z - antes.z).length())
	var sitios: Array = d["objetos"]
	for s: Array in sitios:
		jugador.global_position = Vector3(s[0], altura(s[0], s[1]) + 1.0, s[1])
		jugador.velocity = Vector3.ZERO
		await _esperar(20)
	print("aros recogidos: ", recogidos, "/5")
	var m: Array = d["meta"]
	jugador.global_position = Vector3(m[0], altura(m[0], m[1]) + 1.5, m[1])
	jugador.velocity = Vector3.ZERO
	await _esperar(40)
	print("gana al llegar a la meta: ", ganado)
	get_tree().quit()


# ── capturas del proceso ─────────────────────────────────────────────────────

func _etapa(nombre: String) -> void:
	var plano := nombre in ["calles", "huellas"]
	var foto := nombre in ["foto", "juego", "cajas"]
	var con_cajas := nombre in ["edificios", "cajas"] or (nombre == "juego" and reales == null)
	if reales:
		reales.visible = nombre == "juego"
	suelo.mesh.surface_set_material(0, mat_suelo_plano if plano else (mat_suelo_foto if foto else mat_suelo_liso))
	faldon.visible = not plano
	paredes.visible = con_cajas
	tejados.visible = con_cajas
	if tejados.mesh:
		tejados.mesh.surface_set_material(0, mat_tejado_foto if foto else mat_tejado_liso)
	huellas.visible = nombre == "huellas"
	calles.visible = nombre in ["calles", "huellas", "relieve", "edificios"]
	if calles.mesh:
		calles.mesh.surface_set_material(0, mat_calle_viva if plano else mat_calle)
	puentes.visible = nombre in ["relieve", "edificios", "juego", "cajas"]
	murallas.visible = nombre in ["edificios", "juego", "cajas"]
	agua.visible = nombre in ["relieve", "edificios"]
	mar.visible = not plano and nombre != "foto"
	extras.visible = false
	entorno.background_mode = Environment.BG_COLOR if plano or nombre == "foto" else Environment.BG_SKY


func _capturar(salida: String) -> void:
	if salida.is_empty():
		salida = ProjectSettings.globalize_path("res://").path_join("capturas/" + clave)
	DirAccess.make_dir_recursive_absolute(salida)
	var vista := SubViewport.new()
	vista.size = Vector2i(3840, 2160)
	vista.msaa_3d = Viewport.MSAA_4X
	vista.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vista)
	var camara := Camera3D.new()
	camara.far = 30000.0
	camara.near = 0.5
	vista.add_child(camara)
	camara.current = true
	var capa := CanvasLayer.new()
	vista.add_child(capa)
	var credito := Label.new()
	credito.text = d.get("credito", CREDITO)
	credito.add_theme_font_size_override("font_size", 30)
	credito.add_theme_constant_override("outline_size", 10)
	credito.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	credito.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	credito.position = Vector2(1800, 2095)
	credito.size = Vector2(2005, 50)
	capa.add_child(credito)

	var v: Dictionary = VISTAS.get(clave, VISTAS["alcala"])
	var punto := Vector3(v["x"], altura(v["x"], v["z"]) + 10, v["z"])
	var az := deg_to_rad(float(v["giro"]))
	var el := deg_to_rad(float(v["elevacion"]))
	var general := punto + Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)) * float(v["distancia"])

	var tomas := [
		["01-mapa-calles", "calles", "cenital"],
		["02-mapa-casas", "huellas", "cenital"],
		["03-foto-aerea", "foto", "cenital"],
		["04-relieve", "relieve", "general"],
		["05-casas-levantadas", "edificios", "general"],
		["06-con-la-foto-encima", "juego", "general"],
	]
	if reales:
		tomas[4] = ["05-solo-con-openstreetmap", "cajas", "general"]
		tomas[5] = ["06-con-los-edificios-reales", "juego", "general"]
		tomas.append(["09-de-cerca-openstreetmap", "cajas", "cerca"])
		tomas.append(["10-de-cerca-edificios-reales", "juego", "cerca"])
	for toma: Array in tomas:
		_etapa(toma[1])
		if toma[2] == "cenital":
			camara.projection = Camera3D.PROJECTION_ORTHOGONAL
			camara.size = F * 1.02
			camara.look_at_from_position(Vector3(0, 900, 0), Vector3.ZERO, Vector3.FORWARD)
		elif toma[2] == "cerca":
			var c: Array = v["cerca"]   # x, z, distancia, elevación, giro
			var foco := Vector3(c[0], altura(c[0], c[1]) + 12, c[1])
			var ac := deg_to_rad(float(c[4]))
			var ec := deg_to_rad(float(c[3]))
			camara.projection = Camera3D.PROJECTION_PERSPECTIVE
			camara.fov = 45
			camara.look_at_from_position(foco + Vector3(sin(ac) * cos(ec), sin(ec), cos(ac) * cos(ec)) * float(c[2]), foco)
		else:
			camara.projection = Camera3D.PROJECTION_PERSPECTIVE
			camara.fov = 50
			camara.look_at_from_position(general, punto)
		await _guardar(vista, salida, toma[0])

	# a pie, con el personaje en la salida
	_etapa("juego")
	extras.visible = true
	var i: Array = v.get("pie", d["inicio"])
	var m: Array = d["meta"]
	var meta := Vector3(m[0], altura(m[0], m[1]), m[1])
	var objetivo := meta
	var inicio := Vector3(i[0], altura(i[0], i[1]) + 0.5, i[1])
	if v.has("pie_mira"):
		var t: Array = v["pie_mira"]   # x, z y altura de lo que se quiere ver desde la calle
		objetivo = Vector3(t[0], altura(t[0], t[1]) + float(t[2]), t[1])
		var sitio := Vector2.ZERO
		if v.has("pie_desde"):
			sitio = Vector2(v["pie_desde"][0], v["pie_desde"][1])
		else:
			sitio = await _buscar_vista(objetivo)
		inicio = Vector3(sitio.x, altura(sitio.x, sitio.y) + 0.3, sitio.y)
	var hacia := (objetivo - inicio) * Vector3(1, 0, 1)
	hacia = hacia.normalized()
	var mat_jugador := _color_plano(Color("#E4572E"))
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.35
	capsula.height = 1.7
	capsula.material = mat_jugador
	var figura := MeshInstance3D.new()
	figura.mesh = capsula
	figura.position = inicio + Vector3.UP * 0.85
	add_child(figura)
	var ojo := inicio - hacia * 7.5
	ojo.y = maxf(altura(ojo.x, ojo.z), inicio.y) + 3.4
	var foco := inicio + hacia * 60 + Vector3.UP * 16
	if v.has("pie_mira"):
		ojo = inicio + Vector3.UP * 2.3
		figura.position += hacia * 5.0
		figura.position.y = altura(figura.position.x, figura.position.z) + 0.85
		foco = objetivo - Vector3.UP * 8
	camara.projection = Camera3D.PROJECTION_PERSPECTIVE
	camara.fov = 62
	camara.look_at_from_position(ojo, foco)
	var hud := Label.new()
	hud.text = "%s   0/5 aros   00:00" % d["nombre"]
	hud.add_theme_font_size_override("font_size", 72)
	hud.add_theme_constant_override("outline_size", 18)
	hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	hud.position = Vector2(80, 60)
	capa.add_child(hud)
	await _guardar(vista, salida, "07-a-pie")
	hud.visible = false
	figura.visible = false

	camara.fov = 50
	var desde := meta + Vector3(sin(az) * 190, 95, cos(az) * 190)
	camara.look_at_from_position(desde, meta + Vector3.UP * 8)
	await _guardar(vista, salida, "08-la-meta")


func _buscar_vista(objetivo: Vector3) -> Vector2:
	# un punto de calle, ni muy cerca ni muy lejos, desde el que se vea `objetivo` sin una casa delante
	var forma := ConcavePolygonShape3D.new()
	forma.backface_collision = true
	forma.set_faces(caras_reales)
	var colision := CollisionShape3D.new()
	colision.shape = forma
	var cuerpo := StaticBody3D.new()
	cuerpo.add_child(colision)
	add_child(cuerpo)
	for k in 3:
		await get_tree().physics_frame
	var espacio := get_world_3d().direct_space_state
	var mejor := Vector2(d["inicio"][0], d["inicio"][1])
	var mejor_nota := -INF
	for calle: Dictionary in d["calles"]:
		var pts: Array = calle["p"]
		for k in pts.size() - 1:
			var a := Vector2(pts[k][0], pts[k][1])
			var b := Vector2(pts[k + 1][0], pts[k + 1][1])
			var pasos := maxi(1, int(a.distance_to(b) / 2.0))
			for s in pasos:
				var q := a.lerp(b, s / float(pasos))
				var lejos := q.distance_to(Vector2(objetivo.x, objetivo.z))
				if lejos < 40.0 or lejos > 130.0:
					continue
				var ojo := Vector3(q.x, altura(q.x, q.y) + 2.6, q.y)
				var choque := espacio.intersect_ray(PhysicsRayQueryParameters3D.create(ojo, objetivo))
				if not choque.is_empty() and Vector3(choque["position"]).distance_to(objetivo) > 16.0:
					continue
				# y que haya calle despejada por delante, para que se vea al personaje
				var hacia := ((objetivo - ojo) * Vector3(1, 0, 1)).normalized()
				var tapado := false
				for abanico: float in [-0.22, 0.0, 0.22]:
					var fin := ojo + hacia.rotated(Vector3.UP, abanico) * (22.0 if abanico == 0.0 else 11.0)
					fin.y = altura(fin.x, fin.z) + 1.3
					if not espacio.intersect_ray(PhysicsRayQueryParameters3D.create(ojo, fin)).is_empty():
						tapado = true
				if tapado:
					continue
				var nota := -absf(lejos - 75.0)
				if nota > mejor_nota:
					mejor_nota = nota
					mejor = q
	cuerpo.queue_free()
	return mejor


func _guardar(vista: SubViewport, salida: String, nombre: String) -> void:
	for k in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var imagen := vista.get_texture().get_image()
	var ruta := salida.path_join(nombre + ".jpg")
	var error := imagen.save_jpg(ruta, 0.92)
	print(nombre, "  ", "ok" if error == OK else "ERROR %d" % error)
