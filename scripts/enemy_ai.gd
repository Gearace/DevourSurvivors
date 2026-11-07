extends Node2D
## EnemyAI — 敌人行为控制器（M2.1 智进化版 v2）
## 行为模型 (蛇类目标导向):
##   出生 → 选场内安全区目标点 → 走过去停留 → 玩家靠近则换新目标(远离玩家) → 偶尔挑衅反冲

# ─── 场地与边界 (与 enemy_base 物理 clamp 同源, 720x1280) ──
const ARENA_SIZE := Vector2(720.0, 1280.0)
const BOUNDARY_MARGIN := 60.0
const SAFE_MARGIN := 150.0    # 游荡目标点安全区 (离墙至少 150px)

# ─── 内部状态 ─────────────────────────────────────────
var _velocity: Vector2 = Vector2.ZERO
var _noise_t: float = 0.0
var _state: int = 0  # 0=wander, 1=flee, 2=edge
var _wander_target: Vector2 = Vector2.ZERO
var _wander_dwell: float = 0.0
var _dodge_axis: float = 0.0
var _dodge_timer: float = 0.0
var _probe_dir: Vector2 = Vector2.ZERO
var _probe_end: float = 0.0
var _probe_cooldown: float = 0.0
var _enemy_root: Node2D = null

func _ready() -> void:
	_enemy_root = get_parent() as Node2D

func _physics_process(delta: float) -> void:
	var enemy = _enemy_root
	if enemy == null or not enemy.active:
		return

	var dist = enemy.distance_to_player()
	var base_speed = enemy.speed
	_noise_t += delta

	var dodge_chance: float = _safe_float(enemy, "dodge_chance", 0.0)
	var probe_chance: float = _safe_float(enemy, "probe_chance", 0.0)
	var lead_window: float = _safe_float(enemy, "predict_lead", 0.4)

	if _probe_cooldown > 0.0:
		_probe_cooldown -= delta
	if _dodge_timer > 0.0:
		_dodge_timer -= delta
	elif _dodge_axis != 0.0:
		_dodge_axis = 0.0

	if dist < enemy.flee_radius:
		enemy.is_fleeing = true
		if _in_boundary_zone(enemy):
			_state = 2
			_handle_edge(delta, base_speed, enemy)
		else:
			_state = 1
			_handle_flee(delta, base_speed, enemy, dist, lead_window, dodge_chance)
	else:
		enemy.is_fleeing = false
		if _try_probe(enemy, probe_chance) and _probe_dir.length() > 0.1:
			_state = 2
			_handle_probe(delta, base_speed, enemy)
		else:
			_state = 0
			_handle_wander(delta, base_speed, enemy)

	enemy.global_position += _velocity * delta

## ─── 边界检测 / 边界摆脱 ─────────────────────────────
func _in_boundary_zone(enemy: Node2D) -> bool:
	var p = enemy.global_position
	return (p.x < BOUNDARY_MARGIN or p.x > ARENA_SIZE.x - BOUNDARY_MARGIN or
			p.y < BOUNDARY_MARGIN or p.y > ARENA_SIZE.y - BOUNDARY_MARGIN)

## 边界摆脱: 贴墙轴强制切向分量 + 远离玩家分量合成 → 永不站桩
func _handle_edge(_delta: float, base_speed: float, enemy: Node2D) -> void:
	var p = enemy.global_position
	var away = enemy.get_flee_direction()
	var v = away
	if p.x < BOUNDARY_MARGIN:
		v.x = maxf(v.x, 0.2)
	elif p.x > ARENA_SIZE.x - BOUNDARY_MARGIN:
		v.x = minf(v.x, -0.2)
	if p.y < BOUNDARY_MARGIN:
		v.y = maxf(v.y, 0.2)
	elif p.y > ARENA_SIZE.y - BOUNDARY_MARGIN:
		v.y = minf(v.y, -0.2)
	var dir = v.normalized()
	if dir == Vector2.ZERO:
		dir = Vector2(1.0 if p.x < ARENA_SIZE.x * 0.5 else -1.0, 1.0 if p.y < ARENA_SIZE.y * 0.5 else -1.0).normalized()
	var speed = base_speed * enemy.flee_speed_mult * 1.15
	_velocity = _velocity.lerp(dir * speed, 0.15)

## ─── 游荡 (目标点驱动, 蛇类 AI) ─────────────────────
func _pick_wander_target(enemy: Node2D, force_flee: bool) -> void:
	var p = enemy.global_position
	if enemy.player_ref != null and force_flee:
		var away = enemy.get_flee_direction()
		var cand = p + away * randf_range(200.0, 400.0)
		_wander_target = _clamp_arena(cand, SAFE_MARGIN)
	else:
		_wander_target = Vector2(
			randf_range(SAFE_MARGIN, ARENA_SIZE.x - SAFE_MARGIN),
			randf_range(SAFE_MARGIN, ARENA_SIZE.y - SAFE_MARGIN))

func _clamp_arena(p: Vector2, margin: float) -> Vector2:
	return Vector2(clampf(p.x, margin, ARENA_SIZE.x - margin), clampf(p.y, margin, ARENA_SIZE.y - margin))

func _handle_wander(delta: float, base_speed: float, enemy: Node2D) -> void:
	var dist = enemy.distance_to_player()
	var to_target = _wander_target - enemy.global_position
	if enemy.player_ref != null and dist < enemy.flee_radius * 1.2:
		_pick_wander_target(enemy, true)
		_wander_dwell = 0.0
		to_target = _wander_target - enemy.global_position
	if to_target.length() < 30.0 or _wander_target == Vector2.ZERO:
		if _wander_dwell <= 0.0:
			_pick_wander_target(enemy, false)
			_wander_dwell = randf_range(0.8, 2.5)
			to_target = _wander_target - enemy.global_position
	if _wander_dwell > 0.0:
		_wander_dwell -= delta
		_velocity = _velocity.lerp(Vector2.ZERO, 0.2)
		return
	var dir = to_target.normalized()
	var speed: float = base_speed * enemy.wander_speed_mult
	if dist < enemy.flee_radius * 1.5:
		speed *= 1.8
	var target_v = dir * speed
	if _in_boundary_zone(enemy):
		var center_dir = (Vector2(ARENA_SIZE * 0.5) - enemy.global_position).normalized()
		target_v = (target_v + center_dir * speed * 0.5).normalized() * speed
	_velocity = _velocity.lerp(target_v, 0.1)

## ─── 挑衅 / 试探 ─────────────────────────────────────
func _try_probe(enemy: Node2D, probe_chance: float) -> bool:
	if probe_chance <= 0.0 or _probe_cooldown > 0.0 or _probe_dir.length() > 0.1:
		return false
	if randf() > probe_chance:
		return false
	_probe_dir = enemy.get_flee_direction() * -1.0
	_probe_end = _noise_t + 0.5
	_probe_cooldown = randf_range(5.0, 10.0)
	enemy.trigger_fear(0.25)
	return true

func _handle_probe(_delta: float, base_speed: float, enemy: Node2D) -> void:
	if _noise_t < _probe_end:
		var target = _probe_dir * base_speed * 1.2
		_velocity = _velocity.lerp(target, 0.25)
	else:
		var away = enemy.get_flee_direction()
		var target = away * base_speed * enemy.flee_speed_mult * 1.4
		_velocity = _velocity.lerp(target, 0.3)
		if _noise_t >= _probe_end + 0.2:
			_probe_dir = Vector2.ZERO

## ─── 逃跑: 预判 + 侧闪 ───────────────────────────────
func _handle_flee(delta: float, base_speed: float, enemy: Node2D, dist: float, lead_window: float, dodge_chance: float) -> void:
	var player = enemy.player_ref
	var away = enemy.get_flee_direction()
	var future = away
	if player != null and lead_window > 0.0:
		var pvel = _player_velocity(player)
		var player_ahead = player.global_position + pvel * lead_window
		future = (enemy.global_position - player_ahead).normalized()
	var urgency = 1.0 - clampf(dist / enemy.flee_radius, 0.0, 1.0)
	var dir = (away * (1.0 - urgency * 0.6) + future * urgency * 0.6).normalized()
	if _dodge_axis == 0.0 and _dodge_timer <= 0.0 and dodge_chance > 0.0 and randf() < dodge_chance * delta * 10.0:
		_dodge_axis = 1.0 if randf() < 0.5 else -1.0
		_dodge_timer = randf_range(0.25, 0.6)
	if _dodge_axis != 0.0:
		var tangent = dir.orthogonal() * _dodge_axis
		dir = (dir + tangent * 0.9).normalized()
	var n = sin(_noise_t * 2.1 + enemy.position.x * 0.01) * 0.5 + sin(_noise_t * 5.3 + enemy.position.y * 0.013) * 0.5
	dir = (dir + Vector2(n, 0.0) * 0.25).normalized()
	var speed = base_speed * enemy.flee_speed_mult
	if dist < 80.0:
		speed *= 1.3
	_velocity = _velocity.lerp(dir * speed, 0.12)

# ─── 工具 ────────────────────────────────────────────
func _player_velocity(player: Node2D) -> Vector2:
	if player is CharacterBody2D:
		return (player as CharacterBody2D).velocity
	if player is Node2D and player.has_method("get_velocity"):
		return player.get_velocity()
	return Vector2.ZERO

func _safe_float(enemy: Node, prop: String, default_value: float) -> float:
	var v = enemy.get(prop)
	if v == null:
		return default_value
	return float(v)

func set_state(state: int) -> void:
	_state = state
