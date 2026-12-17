extends CharacterBody3D
## Tercera persona: WASD para andar, Mayús para correr, espacio para saltar, ratón para mirar, Esc suelta el ratón.

var giro := 0.0
var inclinacion := -0.35
var volando := false
var pivote: Node3D
var camara: Camera3D
var _brazo: SpringArm3D
var _cuerpo: MeshInstance3D


func _ready() -> void:
	var forma := CapsuleShape3D.new()
	forma.radius = 0.35
	forma.height = 1.7
	var colision := CollisionShape3D.new()
	colision.shape = forma
	colision.position.y = 0.85
	add_child(colision)

	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#E4572E")
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.35
	capsula.height = 1.7
	capsula.material = material
	_cuerpo = MeshInstance3D.new()
	_cuerpo.mesh = capsula
	_cuerpo.position.y = 0.85
	add_child(_cuerpo)

	pivote = Node3D.new()
	pivote.position.y = 1.9
	add_child(pivote)
	_brazo = SpringArm3D.new()
	_brazo.spring_length = 6.0
	_brazo.add_excluded_object(get_rid())
	pivote.add_child(_brazo)
	camara = Camera3D.new()
	camara.far = 4000.0
	_brazo.add_child(camara)

	floor_max_angle = deg_to_rad(62)
	floor_snap_length = 0.8


func volar(si: bool) -> void:
	# V: se suelta del suelo y la cámara vuela como un dron; otra V y cae donde esté
	volando = si
	velocity = Vector3.ZERO
	collision_mask = 0 if si else 1
	_cuerpo.visible = not si
	_brazo.spring_length = 0.0 if si else 6.0
	if si:
		global_position.y += 70.0
		inclinacion = -0.55


func _unhandled_input(evento: InputEvent) -> void:
	if evento is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		giro -= evento.relative.x * 0.004
		inclinacion = clampf(inclinacion - evento.relative.y * 0.003, -1.3, 0.5)
	elif evento is InputEventMouseButton and evento.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif evento is InputEventKey and evento.pressed and evento.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _physics_process(delta: float) -> void:
	pivote.rotation = Vector3(inclinacion, giro, 0)
	if volando:
		var mando := Vector3.ZERO
		mando.z = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		mando.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		var sube := float(Input.is_physical_key_pressed(KEY_E) or Input.is_physical_key_pressed(KEY_SPACE)) - float(Input.is_physical_key_pressed(KEY_Q))
		var meta_vel := (Basis.from_euler(Vector3(inclinacion, giro, 0)) * mando.limit_length(1.0) + Vector3.UP * sube) * (90.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 35.0)
		velocity = velocity.lerp(meta_vel, 1.0 - exp(-4.0 * delta))   # arranca y frena suave: queda mejor grabado
		move_and_slide()
		return
	var base := Basis(Vector3.UP, giro)
	var rumbo := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		rumbo -= base.z
	if Input.is_physical_key_pressed(KEY_S):
		rumbo += base.z
	if Input.is_physical_key_pressed(KEY_A):
		rumbo -= base.x
	if Input.is_physical_key_pressed(KEY_D):
		rumbo += base.x
	rumbo = rumbo.normalized() * (14.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 7.0)
	velocity.x = rumbo.x
	velocity.z = rumbo.z
	if not is_on_floor():
		velocity.y -= 18.0 * delta
	elif Input.is_physical_key_pressed(KEY_SPACE):
		velocity.y = 6.0
	move_and_slide()
