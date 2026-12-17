extends Control
## Minimapa con la foto aérea real: dónde estás, hacia dónde miras, la calle, los aros y la meta.
## M abre el mapa entero. G abre Street View en el navegador, en ese mismo punto y mirando hacia el mismo lado.

const METROS_POR_LAT := 110574.0
const VISTA := 220.0          # metros de lado que caben en el minimapa

var juego: Node3D             # pueblo.gd
var foto: Texture2D
var grande := false
var calle := ""
var _tramos: Array = []       # [desde, hasta, nombre] de cada tramo de calle con nombre
var _espera := 0.0
var _lat0 := 0.0
var _lon0 := 0.0
var _metros_por_lon := 0.0
var _zona := Vector2.ZERO     # ancho y fondo del sitio, en metros


func montar(p_juego: Node3D) -> void:
	juego = p_juego
	foto = juego.mat_suelo_foto.albedo_texture
	var b: Array = juego.d["bbox"]   # sur, oeste, norte, este
	_lat0 = (float(b[0]) + float(b[2])) / 2
	_lon0 = (float(b[1]) + float(b[3])) / 2
	_metros_por_lon = 111320.0 * cos(deg_to_rad(_lat0))
	_zona = Vector2(juego.d["ancho"], juego.d["fondo"])
	for c: Dictionary in juego.d["calles"]:
		var nombre: String = c.get("n", "")
		if nombre.is_empty():
			continue
		var p: Array = c["p"]
		for k in p.size() - 1:
			_tramos.append([Vector2(p[k][0], p[k][1]), Vector2(p[k + 1][0], p[k + 1][1]), nombre])
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func latitud() -> float:
	return _lat0 - juego.jugador.global_position.z / METROS_POR_LAT


func longitud() -> float:
	return _lon0 + juego.jugador.global_position.x / _metros_por_lon


func hacia_donde() -> Vector2:
	# en el plano del mapa: x hacia el este, y hacia el sur
	var giro: float = juego.jugador.giro
	return Vector2(-sin(giro), -cos(giro))


func url_street_view() -> String:
	var dir := hacia_donde()
	var rumbo := int(round(fposmod(rad_to_deg(atan2(dir.x, -dir.y)), 360.0))) % 360
	return "https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=%.6f,%.6f&heading=%d" % [latitud(), longitud(), rumbo]


func calle_aqui() -> String:
	var pos: Vector3 = juego.jugador.global_position
	var aqui := Vector2(pos.x, pos.z)
	var mejor := ""
	var cerca := 25.0
	for t: Array in _tramos:
		var dist := aqui.distance_to(Geometry2D.get_closest_point_to_segment(aqui, t[0], t[1]))
		if dist < cerca:
			cerca = dist
			mejor = t[2]
	return mejor


func _unhandled_input(evento: InputEvent) -> void:
	if evento is InputEventKey and evento.pressed and not evento.echo:
		if evento.physical_keycode == KEY_M:
			grande = not grande
		elif evento.physical_keycode == KEY_G:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			juego.apuntar("street view")
			_abrir(url_street_view())


func _abrir(url: String) -> void:
	# con un perfil de Chrome aparte: la ventana sale sin pestañas, marcadores ni cuenta, que esto se graba
	var chrome := "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
	if FileAccess.file_exists(chrome):
		OS.create_process(chrome, ["--user-data-dir=" + ProjectSettings.globalize_path("res://.chrome-grabacion"),
			"--no-first-run", "--no-default-browser-check", "--start-maximized", "--app=" + url])
	else:
		OS.shell_open(url)


func _process(delta: float) -> void:
	var pantalla := get_viewport_rect().size
	var s := pantalla.y / 720.0
	if grande:
		var t := _zona * (pantalla.y * 0.88 / _zona.y)
		if t.x > pantalla.x * 0.92:
			t *= pantalla.x * 0.92 / t.x
		size = t
		position = (pantalla - t) / 2
	else:
		size = Vector2(260, 260) * s
		position = Vector2(pantalla.x - size.x - 18 * s, 18 * s)
	_espera -= delta
	if _espera <= 0.0:
		_espera = 0.2
		calle = calle_aqui()
	queue_redraw()


func _draw() -> void:
	var s := get_viewport_rect().size.y / 720.0
	var pos: Vector3 = juego.jugador.global_position
	var aqui := Vector2(pos.x, pos.z)
	var centro := Vector2.ZERO if grande else aqui
	var escala := size.y / _zona.y if grande else size.x / VISTA
	var en_mapa := func(m: Vector2) -> Vector2: return size / 2 + (m - centro) * escala
	var margen := Vector2(14, 14) * s
	var alto := 62 * s
	var tope := size - margen - (Vector2.ZERO if grande else Vector2(0, alto))

	draw_rect(Rect2(Vector2.ZERO, size), Color("#10141D"))
	draw_texture_rect(foto, Rect2(en_mapa.call(-_zona / 2), _zona * escala), false)
	draw_rect(Rect2(0, size.y - alto, size.x, alto), Color(0, 0, 0, 0.68))

	# la meta y los aros; si quedan fuera, se quedan pegados al borde para saber hacia dónde ir
	var m: Array = juego.d["meta"]
	var meta: Vector2 = en_mapa.call(Vector2(m[0], m[1]))
	meta = meta.clamp(margen, tope)
	draw_circle(meta, 10 * s, Color.WHITE)
	draw_circle(meta, 8 * s, Color("#FF5A1F"))
	for aro: Node3D in juego.objetos:
		var p: Vector2 = en_mapa.call(Vector2(aro.global_position.x, aro.global_position.z))
		p = p.clamp(margen, tope)
		draw_arc(p, 7.5 * s, 0, TAU, 28, Color(0, 0, 0, 0.6), 6 * s, true)
		draw_arc(p, 7.5 * s, 0, TAU, 28, Color("#FFC531"), 3.5 * s, true)

	# tú, con lo que estás mirando
	var yo: Vector2 = en_mapa.call(aqui)
	var dir := hacia_donde()
	var cono := PackedVector2Array([yo])
	for k in 13:
		cono.append(yo + dir.rotated(-0.55 + 1.1 * k / 12.0) * 70 * s)
	draw_colored_polygon(cono, Color(0.35, 0.78, 1.0, 0.30))
	var flecha := PackedVector2Array([yo + dir * 17 * s, yo + dir.rotated(2.5) * 13 * s, yo + dir * -3 * s, yo + dir.rotated(-2.5) * 13 * s])
	draw_colored_polygon(flecha, Color("#1E9BFF"))
	flecha.append(flecha[0])
	draw_polyline(flecha, Color.WHITE, 2 * s, true)

	var letra := ThemeDB.fallback_font
	draw_circle(Vector2(20, 20) * s, 13 * s, Color(0, 0, 0, 0.6))
	draw_string(letra, Vector2(7, 25.5) * s, "N", HORIZONTAL_ALIGNMENT_CENTER, 26 * s, maxi(6, int(15 * s)), Color.WHITE)

	var sitio: String = calle if not calle.is_empty() else String(juego.d["nombre"])
	var ancho := size.x - 20 * s
	draw_string(letra, Vector2(10 * s, size.y - alto + 21 * s), sitio, HORIZONTAL_ALIGNMENT_LEFT, ancho, maxi(6, int(16 * s)), Color.WHITE)
	draw_string(letra, Vector2(10 * s, size.y - alto + 38 * s), "%.5f, %.5f" % [latitud(), longitud()], HORIZONTAL_ALIGNMENT_LEFT, ancho, maxi(6, int(12 * s)), Color("#AFC3D6"))
	draw_string(letra, Vector2(10 * s, size.y - alto + 54 * s), "M %s   ·   G Street View" % ("cerrar" if grande else "mapa"), HORIZONTAL_ALIGNMENT_LEFT, ancho, maxi(6, int(11 * s)), Color("#FFC531"))
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.85), false, 2 * s)
