extends Node2D
## MiniMap — 右上角小地图
## 720x1280 场地缩放到 80x142, 实时显示所有敌人/玩家位置

const ARENA_W := 720.0
const ARENA_H := 1280.0
const MAP_W := 80.0
const MAP_H := 142.0
const MARGIN := 8.0

var _pool: Node
var _player: Node
var _sx: float = 0.0
var _sy: float = 0.0

func _ready() -> void:
	z_index = 20
	position = Vector2(ARENA_W - MAP_W - MARGIN, MARGIN)
	_sx = MAP_W / ARENA_W
	_sy = MAP_H / ARENA_H
	# MiniMapLayer(MiniMap 的父) 是 MainGame 的子节点, 所以 ../ 就是 MainGame
	var main = get_node_or_null("../..")
	if main:
		_pool = main.get_node_or_null("ObjectPool")
		_player = main.get_node_or_null("Player")

func _draw() -> void:
	# 背景 + 边框
	draw_rect(Rect2(0.0, 0.0, MAP_W, MAP_H), Color(0.0, 0.0, 0.1, 0.55))
	draw_rect(Rect2(0.0, 0.0, MAP_W, MAP_H), Color(1.0, 1.0, 1.0, 0.3), false, 1.0)
	# 敌人
	if _pool and _pool.has_method("get_active_enemies"):
		var enemies = _pool.get_active_enemies()
		for e in enemies:
			if e == null or not e.active:
				continue
			var mp = Vector2(e.global_position.x * _sx, e.global_position.y * _sy)
			var etype: String = String(e.enemy_type)
			var color = Color(1.0, 0.25, 0.25)
			if etype.begins_with("boss"):
				color = Color(1.0, 0.85, 0.0)
			elif etype.begins_with("elite"):
				color = Color(1.0, 0.4, 0.8)
			draw_circle(mp, 2.0, color)
	# 玩家
	if _player:
		var pp = _player.global_position
		draw_circle(Vector2(pp.x * _sx, pp.y * _sy), 3.0, Color(0.3, 1.0, 0.3))

func _process(_delta: float) -> void:
	queue_redraw()
