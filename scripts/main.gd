extends Node3D
# =====================================================================
#  DOG QUEST VR: "Пыльный Барон и пропавшие мячики"
#  Настройки ниже можно менять под себя.
# =====================================================================

const DOG_NAME := "Бобик"          # <-- как зовут твою собаку
const DOG_MODEL_YAW := 0.0         # <-- если пёс смотрит назад, поставь 3.14159
const DOG_SPEED := 1.8             # скорость собаки, м/с
const VILLAIN_SPEED := 0.35        # скорость робота-злодея, м/с
const VILLAIN_STOP_DIST := 2.0     # на таком расстоянии от игрока робот останавливается
const GRAB_RADIUS := 0.22          # радиус захвата рукой
const HIT_RADIUS := 0.45           # радиус попадания в робота
const ROOM_HALF := 5.0             # половина размера комнаты

enum Chapter { FETCH_BALLS, SAUSAGES, BOSS, WIN }
enum DogState { IDLE, TO_ITEM, TO_PLAYER }

var chapter: Chapter = Chapter.FETCH_BALLS
var delivered := 0
var villain_hp := 3

var xr_origin: XROrigin3D
var head: Node3D
var left_hand: XRController3D
var right_hand: XRController3D
var story_label: Label3D

var dog: Node3D
var dog_pivot: Node3D
var dog_mouth: Node3D
var bark_label: Label3D
var bark_timer := 0.0
var dog_state: DogState = DogState.IDLE
var dog_item: RigidBody3D = null

var villain: Node3D
var villain_mat: StandardMaterial3D
var villain_flash := 0.0

var items: Array[RigidBody3D] = []
var hand_item := {}
var hand_last_pos := {}
var hand_vel := {}

var has_pending := false
var pending_chapter: Chapter = Chapter.FETCH_BALLS
var pending_timer := 0.0

var ball_colors := [Color(1, 0.3, 0.3), Color(0.3, 0.6, 1), Color(1, 0.9, 0.2)]


func _ready() -> void:
    _build_world()
    _build_dog()
    _build_villain()
    _setup_xr()
    _start_chapter(Chapter.FETCH_BALLS)


func _process(delta: float) -> void:
    _update_hands(delta)
    _update_items(delta)
    _update_dog(delta)
    _update_villain(delta)
    _update_timers(delta)


# ---------------------------------------------------------------------
#  Мир
# ---------------------------------------------------------------------
func _build_world() -> void:
    var world_env := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.55, 0.75, 0.95)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(1, 1, 1)
    env.ambient_light_energy = 0.9
    world_env.environment = env
    add_child(world_env)

    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-55, 35, 0)
    sun.light_energy = 1.2
    add_child(sun)

    # пол и стены
    _add_static_box(Vector3(14, 0.2, 14), Vector3(0, -0.1, 0), Color(0.62, 0.45, 0.3))
    _add_static_box(Vector3(10.4, 3, 0.2), Vector3(0, 1.5, -ROOM_HALF), Color(0.92, 0.87, 0.75))
    _add_static_box(Vector3(10.4, 3, 0.2), Vector3(0, 1.5, ROOM_HALF), Color(0.92, 0.87, 0.75))
    _add_static_box(Vector3(0.2, 3, 10.4), Vector3(-ROOM_HALF, 1.5, 0), Color(0.85, 0.9, 0.95))
    _add_static_box(Vector3(0.2, 3, 10.4), Vector3(ROOM_HALF, 1.5, 0), Color(0.85, 0.9, 0.95))

    # стол-препятствие
    _add_static_box(Vector3(1.2, 0.75, 0.8), Vector3(-3, 0.375, -3), Color(0.5, 0.35, 0.2))

    # коврик (только картинка, без коллизии)
    var rug := MeshInstance3D.new()
    var rug_mesh := BoxMesh.new()
    rug_mesh.size = Vector3(2.2, 0.02, 1.6)
    rug.mesh = rug_mesh
    rug.material_override = _mat(Color(0.7, 0.15, 0.15))
    rug.position = Vector3(0, 0.01, -1.6)
    add_child(rug)


func _add_static_box(size: Vector3, pos: Vector3, color: Color) -> void:
    var body := StaticBody3D.new()
    body.position = pos
    var mi := MeshInstance3D.new()
    var bm := BoxMesh.new()
    bm.size = size
    mi.mesh = bm
    mi.material_override = _mat(color)
    body.add_child(mi)
    var cs := CollisionShape3D.new()
    var bs := BoxShape3D.new()
    bs.size = size
    cs.shape = bs
    body.add_child(cs)
    add_child(body)


func _mat(c: Color) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = c
    m.roughness = 0.8
    return m


# ---------------------------------------------------------------------
#  Собака
# ---------------------------------------------------------------------
func _build_dog() -> void:
    dog = Node3D.new()
    dog.position = Vector3(1.6, 0, -1.6)
    add_child(dog)

    dog_pivot = Node3D.new()
    dog.add_child(dog_pivot)

    var model: Node3D = null
    var res = load("res://dog_realistic.glb")
    if res is PackedScene:
        model = res.instantiate() as Node3D
    if model == null:
        model = _fallback_dog()
    model.rotation.y = DOG_MODEL_YAW
    dog_pivot.add_child(model)

    # "рот" собаки, куда прилипает мяч
    dog_mouth = Node3D.new()
    dog_mouth.position = Vector3(0, 0.5, -0.3)
    dog_pivot.add_child(dog_mouth)

    bark_label = Label3D.new()
    bark_label.text = "Гав!"
    bark_label.font_size = 64
    bark_label.pixel_size = 0.004
    bark_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    bark_label.no_depth_test = true
    bark_label.position = Vector3(0, 1.0, 0)
    bark_label.visible = false
    dog.add_child(bark_label)


func _fallback_dog() -> Node3D:
    var n := Node3D.new()
    var mi := MeshInstance3D.new()
    var cap := CapsuleMesh.new()
    cap.radius = 0.15
    cap.height = 0.6
    mi.mesh = cap
    mi.material_override = _mat(Color(0.7, 0.5, 0.25))
    mi.position = Vector3(0, 0.35, 0)
    n.add_child(mi)
    return n


func _update_dog(delta: float) -> void:
    if bark_timer > 0.0:
        bark_timer -= delta
        if bark_timer <= 0.0:
            bark_label.visible = false

    match dog_state:
        DogState.IDLE:
            var target := _nearest_free_item(dog.global_position)
            if target != null:
                dog_item = target
                dog_state = DogState.TO_ITEM
        DogState.TO_ITEM:
            if not _dog_item_valid() or dog_item.get_meta("state") != "free":
                _reset_dog()
                return
            if _dog_walk_to(dog_item.global_position, 0.35, delta):
                dog_item.set_meta("state", "dog")
                dog_item.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
                dog_item.freeze = true
                dog_state = DogState.TO_PLAYER
        DogState.TO_PLAYER:
            if not _dog_item_valid():
                _reset_dog()
                return
            dog_item.global_position = dog_mouth.global_position
            if _dog_walk_to(xr_origin.global_position, 1.0, delta):
                _deliver()


func _dog_walk_to(target: Vector3, stop_dist: float, delta: float) -> bool:
    var to := Vector3(target.x - dog.global_position.x, 0.0, target.z - dog.global_position.z)
    var dist := to.length()
    if dist > 0.01:
        _face(to)
    if dist <= stop_dist + 0.05:
        return true
    dog.global_position += to.normalized() * minf(DOG_SPEED * delta, dist - stop_dist)
    return false


func _face(dir: Vector3) -> void:
    # -Z у pivot — это "перед" собаки
    var target_yaw := atan2(-dir.x, -dir.z)
    dog_pivot.rotation.y = lerp_angle(dog_pivot.rotation.y, target_yaw, 0.15)


func _nearest_free_item(from: Vector3) -> RigidBody3D:
    var best: RigidBody3D = null
    var best_d := INF
    for it in items:
        if not is_instance_valid(it) or it.get_meta("state") != "free":
            continue
        var d := Vector2(it.global_position.x, it.global_position.z).distance_to(Vector2(from.x, from.z))
        if d < best_d:
            best_d = d
            best = it
    return best


func _dog_item_valid() -> bool:
    return is_instance_valid(dog_item) and not dog_item.is_queued_for_deletion()


func _reset_dog() -> void:
    dog_state = DogState.IDLE
    dog_item = null


func _deliver() -> void:
    var it := dog_item
    _reset_dog()
    it.freeze = false
    it.global_position = dog_mouth.global_position
    it.linear_velocity = Vector3.ZERO
    it.angular_velocity = Vector3.ZERO
    if chapter == Chapter.BOSS:
        # в бою мячи остаются лежать, чтобы их можно было бросать снова
        it.set_meta("state", "rest")
    else:
        it.set_meta("state", "done")
        it.set_meta("life", 2.5)
    delivered += 1
    bark_label.visible = true
    bark_timer = 0.8
    _check_goal()


# ---------------------------------------------------------------------
#  Робот-злодей
# ---------------------------------------------------------------------
func _build_villain() -> void:
    villain = Node3D.new()
    villain.position = Vector3(2.5, 0, -4.0)
    add_child(villain)

    villain_mat = _mat(Color(0.2, 0.2, 0.25))
    var body := MeshInstance3D.new()
    var bm := BoxMesh.new()
    bm.size = Vector3(0.5, 0.15, 0.5)
    body.mesh = bm
    body.material_override = villain_mat
    body.position = Vector3(0, 0.08, 0)
    villain.add_child(body)

    var eye := MeshInstance3D.new()
    var sm := SphereMesh.new()
    sm.radius = 0.05
    sm.height = 0.1
    eye.mesh = sm
    var eye_mat := StandardMaterial3D.new()
    eye_mat.albedo_color = Color(1, 0, 0)
    eye_mat.emission_enabled = true
    eye_mat.emission = Color(1, 0, 0)
    eye.material_override = eye_mat
    eye.position = Vector3(0, 0.2, -0.22)
    villain.add_child(eye)

    var name_label := Label3D.new()
    name_label.text = "Пыльный Барон"
    name_label.font_size = 48
    name_label.pixel_size = 0.004
    name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    name_label.no_depth_test = true
    name_label.position = Vector3(0, 0.6, 0)
    villain.add_child(name_label)

    villain.visible = false


func _update_villain(delta: float) -> void:
    if villain_flash > 0.0:
        villain_flash -= delta
        villain_mat.albedo_color = Color(1, 1, 1) if villain_flash > 0.0 else Color(0.2, 0.2, 0.25)
    if not villain.visible or villain_hp <= 0:
        return
    var target := xr_origin.global_position
    var to := Vector3(target.x - villain.global_position.x, 0.0, target.z - villain.global_position.z)
    if to.length() > VILLAIN_STOP_DIST:
        villain.global_position += to.normalized() * VILLAIN_SPEED * delta
        villain.look_at(Vector3(target.x, villain.global_position.y, target.z), Vector3.UP)


func _villain_hit(it: RigidBody3D) -> void:
    it.set_meta("state", "free")
    it.linear_velocity = Vector3(randf_range(-1.0, 1.0), 2.0, randf_range(-1.0, 1.0))
    var push := villain.global_position - it.global_position
    push.y = 0.0
    if push.length() > 0.01:
        villain.global_position += push.normalized() * 0.3
    villain_hp -= 1
    villain_flash = 0.2
    if villain_hp <= 0:
        _win()
    else:
        story_label.text = "Бам! Пыльный Барон дымится. Осталось попаданий: %d" % villain_hp


# ---------------------------------------------------------------------
#  Мячи / колбаски
# ---------------------------------------------------------------------
func _spawn_item(pos: Vector3, color: Color, sausage: bool) -> RigidBody3D:
    var rb := RigidBody3D.new()
    rb.mass = 0.3
    rb.continuous_cd = true
    var pm := PhysicsMaterial.new()
    pm.bounce = 0.6
    pm.friction = 0.7
    rb.physics_material_override = pm

    var mi := MeshInstance3D.new()
    var col := CollisionShape3D.new()
    if sausage:
        var cap := CapsuleMesh.new()
        cap.radius = 0.05
        cap.height = 0.3
        mi.mesh = cap
        var cs := CapsuleShape3D.new()
        cs.radius = 0.05
        cs.height = 0.3
        col.shape = cs
        rb.rotation_degrees = Vector3(0, 0, 90)
    else:
        var sm := SphereMesh.new()
        sm.radius = 0.12
        sm.height = 0.24
        mi.mesh = sm
        var ss := SphereShape3D.new()
        ss.radius = 0.12
        col.shape = ss
    mi.material_override = _mat(color)
    rb.add_child(mi)
    rb.add_child(col)
    rb.position = pos
    rb.set_meta("state", "free")
    add_child(rb)
    items.append(rb)
    return rb


func _random_spawn_pos() -> Vector3:
    return Vector3(randf_range(-2.0, 2.0), 0.5, randf_range(-3.0, -0.9))


func _clear_items() -> void:
    for it in items:
        if is_instance_valid(it):
            it.queue_free()
    items.clear()
    hand_item.clear()
    dog_item = null


func _cleanup_items() -> void:
    var alive: Array[RigidBody3D] = []
    for it in items:
        if is_instance_valid(it) and not it.is_queued_for_deletion():
            alive.append(it)
    items = alive


func _update_items(delta: float) -> void:
    _cleanup_items()
    var center := villain.global_position + Vector3(0, 0.2, 0)
    for it in items.duplicate():
        var state: String = it.get_meta("state")
        if state == "thrown":
            if chapter == Chapter.BOSS and villain.visible and it.global_position.distance_to(center) < HIT_RADIUS:
                _villain_hit(it)
            elif it.linear_velocity.length() < 0.15:
                it.set_meta("state", "free")
        elif state == "done":
            var life: float = it.get_meta("life") - delta
            if life <= 0.0:
                items.erase(it)
                it.queue_free()
            else:
                it.set_meta("life", life)


# ---------------------------------------------------------------------
#  Руки и управление
# ---------------------------------------------------------------------
func _setup_xr() -> void:
    xr_origin = XROrigin3D.new()
    add_child(xr_origin)

    var xr_ok := false
    var interface := XRServer.find_interface("OpenXR")
    if interface and interface.initialize():
        XRServer.primary_interface = interface
        get_viewport().use_xr = true
        xr_ok = true

    if xr_ok:
        var xr_cam := XRCamera3D.new()
        xr_origin.add_child(xr_cam)
        head = xr_cam
    else:
        # запасной вариант для проверки без очков
        var cam := Camera3D.new()
        cam.position = Vector3(0, 1.6, 0)
        xr_origin.add_child(cam)
        cam.current = true
        head = cam

    left_hand = _make_hand("left_hand")
    right_hand = _make_hand("right_hand")

    story_label = Label3D.new()
    story_label.font_size = 40
    story_label.pixel_size = 0.0015
    story_label.width = 760
    story_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    story_label.outline_size = 12
    story_label.modulate = Color(1, 1, 0.85)
    story_label.position = Vector3(0, -0.15, -1.1)
    head.add_child(story_label)


func _make_hand(tracker_name: String) -> XRController3D:
    var hand := XRController3D.new()
    hand.tracker = tracker_name
    xr_origin.add_child(hand)
    var mi := MeshInstance3D.new()
    var sm := SphereMesh.new()
    sm.radius = 0.035
    sm.height = 0.07
    mi.mesh = sm
    mi.material_override = _mat(Color(0.95, 0.95, 1.0))
    hand.add_child(mi)
    hand.button_pressed.connect(_on_button_pressed.bind(hand))
    hand.button_released.connect(_on_button_released.bind(hand))
    return hand


func _on_button_pressed(button: String, hand: XRController3D) -> void:
    if button == "trigger_click":
        _try_grab(hand)
    elif button == "ax_button" and chapter == Chapter.WIN:
        _start_chapter(Chapter.FETCH_BALLS)


func _on_button_released(button: String, hand: XRController3D) -> void:
    if button == "trigger_click":
        _release(hand)


func _try_grab(hand: XRController3D) -> void:
    if hand_item.has(hand):
        return
    var best: RigidBody3D = null
    var best_d := GRAB_RADIUS
    for it in items:
        if not is_instance_valid(it):
            continue
        var st: String = it.get_meta("state")
        if st != "free" and st != "rest":
            continue
        var d := it.global_position.distance_to(hand.global_position)
        if d < best_d:
            best_d = d
            best = it
    if best == null:
        return
    best.set_meta("state", "held")
    best.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
    best.freeze = true
    hand_item[hand] = best


func _release(hand: XRController3D) -> void:
    if not hand_item.has(hand):
        return
    var it: RigidBody3D = hand_item[hand]
    hand_item.erase(hand)
    if not is_instance_valid(it):
        return
    var v: Vector3 = hand_vel.get(hand, Vector3.ZERO)
    it.freeze = false
    it.linear_velocity = v * 1.3
    it.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
    it.set_meta("state", "thrown")


func _update_hands(delta: float) -> void:
    for hand in [left_hand, right_hand]:
        var pos: Vector3 = hand.global_position
        var last: Vector3 = hand_last_pos.get(hand, pos)
        var inst: Vector3 = (pos - last) / maxf(delta, 0.0001)
        var prev: Vector3 = hand_vel.get(hand, Vector3.ZERO)
        hand_vel[hand] = prev.lerp(inst, 0.6)
        hand_last_pos[hand] = pos
    for hand in hand_item.keys():
        var it: RigidBody3D = hand_item[hand]
        if is_instance_valid(it):
            it.global_position = hand.global_position


# ---------------------------------------------------------------------
#  Главы и сюжет
# ---------------------------------------------------------------------
func _start_chapter(ch: Chapter) -> void:
    chapter = ch
    delivered = 0
    has_pending = false
    _clear_items()
    _reset_dog()
    bark_label.visible = false
    villain.visible = (ch == Chapter.BOSS)

    match ch:
        Chapter.FETCH_BALLS:
            for i in 3:
                _spawn_item(_random_spawn_pos(), ball_colors[i], false)
        Chapter.SAUSAGES:
            for i in 4:
                _spawn_item(_random_spawn_pos(), Color(0.95, 0.45, 0.4), true)
        Chapter.BOSS:
            villain_hp = 3
            villain.global_position = Vector3(2.5, 0, -4.0)
            for i in 3:
                _spawn_item(_random_spawn_pos(), ball_colors[i], false)

    story_label.text = _story_for(ch)


func _check_goal() -> void:
    if has_pending:
        return
    if chapter == Chapter.FETCH_BALLS and delivered >= 3:
        _schedule_next(Chapter.SAUSAGES, "Ура! %s принёс все мячики! Но на полу нашлись крошки... Они ведут на кухню." % DOG_NAME)
    elif chapter == Chapter.SAUSAGES and delivered >= 4:
        _schedule_next(Chapter.BOSS, "Колбаски на месте! Но из-под стола вдруг выкатился робот-пылесос с красными глазами...")


func _schedule_next(next: Chapter, text: String) -> void:
    has_pending = true
    pending_chapter = next
    pending_timer = 3.0
    story_label.text = text


func _update_timers(delta: float) -> void:
    if has_pending:
        pending_timer -= delta
        if pending_timer <= 0.0:
            _start_chapter(pending_chapter)


func _win() -> void:
    chapter = Chapter.WIN
    has_pending = false
    villain.visible = false
    _clear_items()
    _reset_dog()
    story_label.text = _story_for(Chapter.WIN)


func _story_for(ch: Chapter) -> String:
    match ch:
        Chapter.FETCH_BALLS:
            return "Утро. %s проснулся и понял: все его мячики пропали! Возьми мяч курком (указательный палец) и брось. Пёс принесёт его обратно. Нужно вернуть 3 мяча." % DOG_NAME
        Chapter.SAUSAGES:
            return "Колбаски пропали с кухни! Собери 4 колбаски и отнеси их %s. Бери курком и бросай." % DOG_NAME
        Chapter.BOSS:
            return "Пыльный Барон хочет собрать все мячи в свою коллекцию! Брось мяч в него 3 раза, чтобы остановить робота."
        Chapter.WIN:
            return "Барон сдался и тихо уехал за дверь. %s гордо виляет хвостом. Конец! Нажми A или X, чтобы сыграть снова." % DOG_NAME
    return ""
