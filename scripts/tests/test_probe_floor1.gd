extends SceneTree
## 探针: 主场景实机跑 5 只小怪 → 全吞完 → 断言 4选1 弹窗出现 + 状态 LEVEL_UP
## 运行: godot --headless --script res://scripts/tests/test_probe_floor1.gd
## 说明: 用 process_frame 轮询 (不依赖 create_timer), 手动 despawn 模拟吞噬

const WAIT_FRAMES := 720
const POLL_EVERY := 12

func _inject_autoloads() -> void:
	# 项目 autoload (GameManager/EventBus/UpgradeSystem/UpgradePopup) 在测试场景下需手动挂 root
	var gm = load("res://scripts/game_manager.gd").new()
	gm.name = "GameManager"
	root.add_child(gm)
	var eb = load("res://scripts/event_bus.gd").new()
	eb.name = "EventBus"
	root.add_child(eb)
	var us = load("res://scripts/upgrade_system.gd").new()
	us.name = "UpgradeSystem"
	root.add_child(us)

func _initialize() -> void:
	_inject_autoloads()
	var packed = load("res://scenes/main_game.tscn") as PackedScene
	var main = packed.instantiate()
	root.add_child(main)
	# 注入 UpgradePopup 到 MainGame (项目 autoload, 测试场景需手动挂到场景下)
	var main2 = root.get_node_or_null("MainGame")
	var up_probe = load("res://scripts/upgrade_popup.gd").new()
	up_probe.name = "UpgradePopup"
	main2.add_child(up_probe)

	# 等场景 _ready (await 1.0s timer) 走完 + 启动
	var frame: int = 0
	while frame < WAIT_FRAMES:
		await process_frame
		frame += 1

	main2 = root.get_node_or_null("MainGame")
	var sp = main2.get_node_or_null("WaveSpawner") if main2 else null
	var up = main2.get_node_or_null("UpgradePopup") if main2 else null
	var gm = root.get_node_or_null("GameManager")
	var pool = main2.get_node_or_null("ObjectPool") if main2 else null

	print("[PROBE] 场景就绪 — WaveSpawner=", sp != null, " UpgradePopup=", up != null, " ObjectPool=", pool != null)
	if sp == null or up == null or pool == null or gm == null:
		print("[PROBE] 缺关键节点, 无法探针 → FAIL")
		quit(1)
		return

	# 模拟吞噬: 每 POLL_EVERY 帧把活跃敌人 despawn, 直到清层
	var cleared: bool = false
	var f2: int = 0
	while f2 < WAIT_FRAMES:
		await process_frame
		f2 += 1
		if f2 % POLL_EVERY == 0:
			var active: Array[Node2D] = pool.get_active_enemies()
			if active.size() > 0:
				for e in active:
					pool.despawn(e)
			if sp.get_remaining_enemies() <= 0:
				cleared = true
				break

	# 清层后再等 ~20 帧让 _check_wave_complete 处理
	for _i in range(20):
		await process_frame
	cleared = sp.get_remaining_enemies() <= 0

	var visible_now: bool = up.visible
	var state_now: int = -1
	if gm != null:
		state_now = gm.current_state
	var want_lvl: int = 2  # GameState.LEVEL_UP
	var passed: bool = visible_now and state_now == want_lvl
	print("[PROBE] 已清层=", cleared, " 4选1 弹窗 visible=", visible_now, " 状态=", state_now, " (期望 LEVEL_UP=", want_lvl, ")")
	if cleared and visible_now:
		print("[PROBE] 结果: PASS — 清层 → 4选1 弹窗正常弹出")
	else:
		print("[PROBE] 结果: FAIL — 清层未触发 4选1 弹窗 (visible=", visible_now, ", state=", state_now, ")")
		# 诊断: 手动触发 4选1, 定位卡在哪一环
		var diag_pool = main2.get_node_or_null("ObjectPool")
		if diag_pool != null:
			print("[PROBE] 诊断 active=", diag_pool.get_active_count(), " spawn_total=", sp.get_wave_spawn_total(), " node_type=", gm.current_node_type if gm != null else -1)
		sp._grant_evolution_card_choice()
		print("[PROBE] 手动 _grant_evolution_card_choice 后 visible=", up.visible, " state=", gm.current_state if gm != null else -1)
	quit(0 if passed else 1)
