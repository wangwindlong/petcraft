extends "res://ui/atlas_ui.gd"
const STAGE = preload("res://presentation/stage.gd")
const FIELD = preload("res://world/field.gd")
const CREATOR = preload("res://ui/creator.gd")
const MAP = preload("res://ui/field_map.gd")
var tab := "wild"
var field
var habitat_label: Label
var distance_label: Label
var gps_coord_label: Label
var gps_chunk_label: Label
var gps_cache_label: Label
var gps_mode_button: Button
var auto_walk_button: Button
var big_map_status_label: Label
var big_map_node
var interact_button: Button
var big_map_open := false
var pending_target := ""
var creator

var selected := "bee"
var stage
var toast: Panel
var toast_label: Label
var message_revision := 0
var host_input: LineEdit
var port_input: SpinBox
var address := "127.0.0.1"
var port := Session.PORT
var previous_state := {}
var journal := []
var journal_id := ""
var playback := 0
var animating := false
var timer_label: Label
var deadline := 0
var server_only := false
var show_rules := false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--port="):
			port = clampi(arg.trim_prefix("--port=").to_int(),1,65535)
	server_only = "--server" in args
	if server_only:
		var error := Session.host(port,true)
		if error != OK:
			push_error("ENet listen failed: %s" % error_string(error))
			get_tree().quit(1)
		else:
			print("Field Atlas server · UDP ",port)
		return
	fonts()
	if DisplayServer.get_name() != "headless":
		get_window().min_size = Vector2i(896,560)
	tab = "creator" if Session.avatar.is_empty() else "wild"
	Session.changed.connect(_on_state)
	Session.notice.connect(_notice)
	_render()

func _notice(text: String) -> void:
	if not is_instance_valid(toast):
		toast=panel(337,86,606,40,DARK)
		toast_label=label("",347,86,586,40,15,CARD,sans,HORIZONTAL_ALIGNMENT_CENTER)
		toast.reparent(self)
		toast_label.reparent(toast)
		toast.z_index=5
	toast_label.text=text
	toast.show()
	message_revision += 1
	var revision := message_revision
	await get_tree().create_timer(3.2).timeout
	if revision == message_revision: toast.hide()

func _on_state() -> void:
	var state := Session.battle
	if not state.is_empty():
		deadline = Time.get_ticks_msec() + int(state.seconds)*1000
		if journal_id != state.id:
			journal_id = state.id
			journal.clear()
			previous_state = {}
			show_rules = false
		if not state.events.is_empty() and (previous_state.get("turn",-1) != state.turn or previous_state.get("winner",-1) != state.winner):
			for event in state.events:
				journal.append(event.text)
			if not previous_state.is_empty():
				var earlier := previous_state
				previous_state = state.duplicate(true)
				_play_turn(earlier,state.events)
				return
		previous_state = state.duplicate(true)
	else:
		previous_state = {}
		journal_id = ""
		playback += 1
		animating = false
	if not animating:
		# A lobby snapshot must not discard edits or interrupt walking.
		if tab=="creator" and is_instance_valid(creator) and state.is_empty() and not creator.is_queued_for_deletion() and creator.is_inside_tree():
			return
		_render()

func _play_turn(before: Dictionary, events: Array) -> void:
	playback += 1
	var generation := playback
	animating = true
	_render(before)
	for event in events:
		if playback != generation:
			return
		if is_instance_valid(stage):
			stage.animate_event(event)
		await get_tree().create_timer(0.52).timeout
	if playback == generation:
		animating = false
		_render()

func _process(_delta: float) -> void:
	if is_instance_valid(field) and field.visible and is_instance_valid(distance_label):
		var telemetry: Dictionary = field.get_geo_telemetry()
		if field.focus_id!="":
			var p = Dex.species[field.focus_id]
			var tracked: bool = not field.target.is_empty()
			habitat_label.text = p.habitat if field.distance<11 or tracked else "风栖谷地"
			distance_label.text = ("%s  ·  %s    %d m" % ["追踪" if tracked else "附近",p.title,roundi(field.distance)])
			interact_button.disabled = field.distance>3.25 or Session.status!="" or Session.lobby.get("busy",false) or Session.lobby.get("ready",false)
			interact_button.text = "E  ·  调查" if field.distance<=3.25 else "靠近灵兽调查"
		else:
			habitat_label.text = telemetry.get("current_biome", "开放原野")
			distance_label.text = "自由探索 · 无灵兽栖息点"
			interact_button.disabled = true
			interact_button.text = "远离栖息谷地"
		if is_instance_valid(gps_coord_label):
			var mode_txt := "PC模拟" if int(telemetry.get("mode", 0)) == 0 else "手机GPS"
			gps_coord_label.text = "%s · %.5f°N  %.5f°E" % [mode_txt, float(telemetry.get("lat", 0.0)), float(telemetry.get("lon", 0.0))]
			var fc: Vector2i = telemetry.get("focus_chunk", Vector2i.ZERO)
			gps_chunk_label.text = "区块 (%d, %d) · %s" % [fc.x, fc.y, str(telemetry.get("current_biome", ""))]
			gps_cache_label.text = "活跃 %d · 命中 %d · 磁盘 %d 块" % [
				int(telemetry.get("active_chunks", 0)),
				int(telemetry.get("hits", 0)),
				int(telemetry.get("disk_chunks", 0)),
			]
		if is_instance_valid(auto_walk_button):
			if field.is_navigating():
				auto_walk_button.text = "取消寻路 %dm" % maxi(1, roundi(field.get_nav_remaining_distance()))
			elif field.is_auto_walking():
				auto_walk_button.text = "停止自动行走"
			else:
				auto_walk_button.text = "自动行走 [R]"
		if is_instance_valid(big_map_status_label):
			if field.is_navigating():
				big_map_status_label.text = "正在自动寻路前往目标 · 剩余 %d m（右键取消）" % maxi(1, roundi(field.get_nav_remaining_distance()))
			else:
				big_map_status_label.text = "单击走过去  ·  双击跑过去  ·  右键取消  ·  滚轮缩放"
	if is_instance_valid(timer_label):
		timer_label.text = "%02d s" % maxi(0,ceili(float(deadline-Time.get_ticks_msec())/1000.0))

func _input(event: InputEvent) -> void:
	if server_only:
		return
	if event is InputEventKey and event.pressed and not event.echo and tab == "wild" and Session.battle.is_empty() and not show_rules:
		if event.physical_keycode == KEY_M:
			_toggle_big_map()
		elif event.physical_keycode == KEY_ESCAPE and big_map_open:
			big_map_open = false
			_render()

func _render(override := {}) -> void:
	if server_only:
		return
	if is_instance_valid(surface):
		remove_child(surface)
		surface.queue_free()
	surface = Control.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.size = Vector2(1280,800)
	add_child(surface)
	stage = null
	timer_label = null
	auto_walk_button = null
	big_map_status_label = null
	big_map_node = null
	var outdoors := tab=="wild" and Session.battle.is_empty()
	if is_instance_valid(field):
		field.visible = outdoors
		field.process_mode = Node.PROCESS_MODE_INHERIT if outdoors else Node.PROCESS_MODE_DISABLED
		if not outdoors:
			field.camera_drag = false
			field.cancel_auto_movement()
	if not outdoors:
		big_map_open = false
		panel(0,0,1280,800,PAGE,Color.TRANSPARENT,0)
	_header()
	if not Session.battle.is_empty():
		_battle(Session.battle if override.is_empty() else override)
	elif tab == "atlas":
		_atlas()
	elif tab=="creator":
		creator=CREATOR.new()
		place(creator,0,72,1280,666)
		creator.saved.connect(_creator_done)
	elif tab == "wild":
		_wild()
	else:
		_network()
	if not outdoors:
		hair(34,754,1212)
		mark("compass",36,767,20,20,MUTE)
		label("FIELD ATLAS   /   灵契调查手册",65,764,350,25,11,MUTE,mono)
		var foot := "图鉴  /  SPECIES" if tab=="atlas" else ("角色  /  TRAVELER" if tab=="creator" else "对战  /  ARENA")
		label(foot,908,763,335,27,12,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	if show_rules:
		_rules()

func _header() -> void:
	panel(0,0,1280,72,DARK,Color.TRANSPARENT,0)
	mark("logo",35,13,46,46,GOLD)
	label("灵 契",93,10,87,49,26,CARD,serif)
	hair(183,23,1,27,Color("67796a"))
	label("FIELD ATLAS",199,12,142,45,16,Color("e5d9b7"),mono)
	var items := [["wild","原野探索"],["atlas","灵兽图鉴"],["net","联机对战"],["creator","我的角色"]]
	for i in items.size():
		var item: Array = items[i]
		var x := 377 + i*130
		var on: bool = tab == item[0]
		label(item[1],x,12,110,45,17,CARD if on else Color("aebfb1"),bold if on else sans,HORIZONTAL_ALIGNMENT_CENTER)
		if on:
			hair(x+31,62,48,3,GOLD)
		if Session.battle.is_empty():
			hit(x,6,110,60,_tab.bind(item[0]))
	panel(1067,19,176,34,Color("304c3f"),Color("55705a"),17)
	mark("leaf",1082,25,20,21,GOLD)
	label("培育口粮",1110,19,68,33,14,Color("e7eadb"))
	label("%02d" % int(Session.profile.get("food",0)),1178,18,50,34,17,GOLD,mono,HORIZONTAL_ALIGNMENT_RIGHT)

func _tab(id: String) -> void:
	tab = id
	_render()

func _title(title: String,english: String,subtitle: String) -> void:
	label(title,34,86,340,63,38,INK,serif)
	label(english,36,143,430,23,12,MUTE,mono)
	label(subtitle,614,109,629,37,16,MUTE,sans,HORIZONTAL_ALIGNMENT_RIGHT)

func _atlas() -> void:
	var p = Dex.species[selected]
	var owned: bool = Session.profile.pets.has(selected)
	var level := int(Session.profile.pets.get(selected,1))
	var rank := Dex.order.find(selected)+1
	_title("灵兽图鉴","SPECIES  /  FIELD GUIDE","已缔契  %02d  /  %02d" % [Session.profile.pets.size(),Dex.order.size()])
	panel(34,183,238,548,CARD,RULE)
	label("物种索引",51,192,133,39,19,INK,bold)
	label("INDEX",190,195,65,35,11,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	hair(49,236,207)
	var page := surface
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	place(scroll,43,248,220,361)
	surface = Control.new()
	surface.custom_minimum_size = Vector2(205,Dex.order.size()*72)
	scroll.add_child(surface)
	for i in Dex.order.size():
		var id: String = Dex.order[i]
		var entry = Dex.species[id]
		var y := i*72
		var on := selected == id
		if on:
			panel(0,y,220,65,Color("dce7d5"),Color("adbea3"))
			hair(0,y+9,3,47,Color("567850"))
		var tint := Color(Dex.TINT[entry.element])
		panel(9,y+8,50,49,tint.lightened(0.55),Color.TRANSPARENT,5)
		portrait(id,9,y+8,50)
		label(entry.title,69,y+5,138,31,17,INK,bold)
		label("%s  /  %s系" % ["%03d" % (i+1),Dex.ELEMENTS[entry.element]],70,y+33,117,23,12,MUTE,mono)
		if Session.profile.pets.has(id):
			mark("diamond",195,y+25,13,13,Color("63855e"))
		hit(0,y,220,65,_select.bind(id),entry.title)
	surface = page
	hair(49,616,207)
	label("出战小队",51,628,110,29,15,INK,bold)
	label("%d / 3" % Session.profile.team.size(),175,628,75,29,13,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in 3:
		var x := 52+i*63
		panel(x,666,53,47,Color("eceee1"),RULE)
		if i < Session.profile.team.size():
			var id: String = Session.profile.team[i]
			portrait(id,x+5,666,44)
			hit(x,666,53,47,_select.bind(id))
		else:
			label("·",x,666,53,47,20,MUTE,mono,HORIZONTAL_ALIGNMENT_CENTER)
	panel(290,183,604,548,CARD,RULE)
	var art = mark("plate",291,184,602,397,INK)
	art.clip_contents = true
	# Clip the contour engraving to its plate.
	var clip := Control.new()
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(clip,291,184,602,397)
	art.reparent(clip,false)
	art.position = Vector2.ZERO
	stage = STAGE.new()
	place(stage,291,214,602,347)
	stage.exhibit(selected)
	label("图版  /  PLATE  %03d" % rank,316,201,275,30,13,Color("415e4b"),mono)
	panel(782,204,88,25,Color("edf0dd"),Color("b6c4a9"),12)
	label("●  %s" % ("已缔契" if owned else "未缔契"),786,203,80,26,12,INK,sans,HORIZONTAL_ALIGNMENT_CENTER)
	label("拖动旋转   ·   滚轮缩放",318,537,295,27,13,Color("465f4e"))
	button("演示动作",778,530,91,32,_demo)
	hair(290,581,604)
	label(p.title,313,592,374,54,34,INK,serif)
	label(p.latin.to_upper(),316,646,304,25,14,MUTE,mono)
	panel(790,605,77,31,Color(Dex.TINT[p.element]).lightened(0.62))
	label("%s属性" % Dex.ELEMENTS[p.element],790,605,77,31,15,INK,bold,HORIZONTAL_ALIGNMENT_CENTER)
	hair(315,678,551)
	label("栖息地",316,688,68,31,14,MUTE)
	label(p.habitat,390,688,192,31,15,INK,bold)
	label("NO. %03d  /  %03d" % [rank,Dex.order.size()],666,690,201,29,12,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	_details(p,level,owned)

func _details(p,level: int,owned: bool) -> void:
	panel(912,183,332,548,CARD,RULE)
	label("培育档案",933,192,184,43,21,INK,serif)
	label("LV. %02d" % level if owned else "野外记录",1125,198,98,31,15,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	hair(933,240,289)
	var stats := Dex.stats(selected,level)
	var rows := [["体力","hp",140],["攻击","attack",38],["速度","speed",32]]
	for i in rows.size():
		var r: Array = rows[i]
		var y := 251+i*34
		label(r[0],934,y,54,28,15,MUTE)
		panel(996,y+11,167,7,Color("e3e7da"),Color.TRANSPARENT,3)
		panel(996,y+11,minf(1,float(stats[r[1]])/r[2])*167,7,[Color("789876"),Color("b7975c"),Color("729795")][i],Color.TRANSPARENT,3)
		label(str(stats[r[1]]),1171,y,52,27,16,INK,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	hair(933,363,289)
	label("技能记录",933,372,175,39,20,INK,serif)
	for i in p.skills.size():
		var skill: Dictionary = Dex.skills[p.skills[i]]
		var y: int = 420+i*54
		mark("pulse" if i==0 else "bolt",935,y+1,36,36,INK,Color("e4e9d9") if i==0 else Color("efe0b8"))
		label(skill.title,983,y-5,221,29,16,INK,bold)
		var desc := "本系伤害  ·  回复 1 能量" if i==0 else "%s伤 +%d  ·  消耗 %d 能量" % [skill.bonus,skill.extra,skill.cost]
		label(desc,983,y+20,240,23,13,MUTE)
	hair(933,528,289)
	paragraph(p.note,934,538,288,70,14)
	var editable: bool = owned and not Session.lobby.get("ready",false) and not Session.lobby.get("busy",false)
	button("培养升级  ·  2 口粮" if owned else "前往野外缔契",933,615,290,44,_train if owned else _track.bind(selected),true,(not editable or Session.profile.food<2 or level>=20) if owned else false)
	var team: Array = Session.profile.team
	if selected in team:
		button("当前首发" if team[0]==selected else "设为首发",933,670,143,39,Session.command.bind("lead",selected),false,not editable or team[0]==selected)
		button("移出小队",1081,670,142,39,Session.command.bind("remove",selected),false,not editable or team.size()<=1)
	else:
		button("小队已满 · 3/3" if team.size()==3 else "编入小队",933,670,290,39,Session.command.bind("add",selected),false,not editable or team.size()>=3)

func _select(id: String) -> void:
	selected = id
	_render()

func _train() -> void:
	Session.command("train",selected)

func _demo() -> void:
	if is_instance_valid(stage) and stage.inspected:
		stage.inspected.play("attack")

func _creator_done() -> void:
	_tab("wild")

func _track(id: String) -> void:
	pending_target = id
	_tab("wild")

func _wild() -> void:
	if not is_instance_valid(field):
		field = FIELD.new()
		add_child(field)
		move_child(field,0)
		field.position=Vector2(0,72)
		field.size=Vector2(1280,728)
		field.engage.connect(_engage)
	field.apply_look()
	if not pending_target.is_empty():
		field.track(pending_target)
		pending_target=""
	panel(30,97,312,94,Color("233c32eb"),Color("89967b"),8)
	mark("compass",48,116,40,40,GOLD)
	habitat_label=label("风栖谷地",100,104,232,44,24,CARD,serif)
	distance_label=label("探索栖息地",49,155,279,25,15,Color("e5d9ac"))
	panel(30,201,312,96,Color("233c32db"),Color("738573"),8)
	gps_coord_label=label("PC模拟 · 31.23040°N  121.47370°E",44,209,286,24,13,Color("f1e3b8"),mono)
	gps_chunk_label=label("区块 (0, 0) · 风栖原野",44,235,286,24,13,CARD)
	gps_cache_label=label("活跃 0 · 命中 0 · 磁盘 0 块",44,261,286,24,12,Color("b9cab9"),mono)
	button("南行 +60m",30,305,99,32,_sim_gps_south)
	button("回风栖谷",136,305,99,32,_sim_gps_home)
	gps_mode_button=button("切换 GPS",242,305,100,32,_toggle_gps_mode)
	var map=MAP.new()
	map.field=field
	map.circular=true
	map.follow_player=true
	map.map_scale=2.0
	map.navigation_attempted.connect(_on_map_navigation)
	place(map,1105,89,144,144)
	auto_walk_button=button("自动行走 [R]",1105,242,144,30,_toggle_auto_walk)
	button("展开地图 [M]",1105,278,144,30,_toggle_big_map)
	panel(30,726,785,46,Color("22392eea"),Color("738573"),6)
	label("WASD 移动   双击W / Shift 快跑   R 自动行走   点击地图 寻路前往   右键 环视",46,728,756,41,14,CARD)
	interact_button=button("靠近灵兽调查",1012,723,229,48,field.investigate,true)
	if not field.target.is_empty():
		button("取消追踪",348,115,101,36,_clear_track)
	if big_map_open:
		_big_map_overlay()

func _big_map_overlay() -> void:
	var cover := ColorRect.new()
	cover.color = Color(0.08,0.15,0.11,0.52)
	cover.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			if not Rect2(390,118,500,564).has_point(ev.position):
				_toggle_big_map()
	)
	place(cover,0,72,1280,728)
	panel(390,118,500,564,Color("1e352bf2"),Color("bca77a"),10)
	label("原野寻路地图",416,132,320,38,24,CARD,serif)
	big_map_status_label = label("单击走过去  ·  双击跑过去  ·  右键取消  ·  滚轮缩放",416,168,456,24,13,Color("d8d5b8"))
	big_map_node = MAP.new()
	big_map_node.field = field
	big_map_node.circular = false
	big_map_node.follow_player = false
	big_map_node.map_scale = 4.2
	big_map_node.navigation_attempted.connect(_on_map_navigation)
	place(big_map_node,420,202,440,420)
	button("关闭地图 [M]",736,632,128,36,_toggle_big_map)

func _on_map_navigation(_world_xz: Vector2, ok: bool) -> void:
	if not ok:
		_notice("目标附近暂无可达路径，请点击开阔地面。")

func _toggle_auto_walk() -> void:
	if is_instance_valid(field):
		if field.is_navigating():
			field.cancel_auto_movement()
		else:
			field.toggle_auto_walk()

func _toggle_big_map() -> void:
	big_map_open = not big_map_open
	_render()

func _sim_gps_south() -> void:
	if is_instance_valid(field):
		field.simulate_gps_step(0.0, -60.0)

func _sim_gps_home() -> void:
	if is_instance_valid(field):
		field.simulate_gps_return_home()

func _toggle_gps_mode() -> void:
	if is_instance_valid(field):
		var m: int = field.toggle_gps_mode()
		_notice("已切换至 %s" % ("手机 GPS 模式" if m == 1 else "PC 行走模拟 GPS 模式"))

func _engage(id: String) -> void:
	Session.command("wild",id)

func _clear_track() -> void:
	field.target=""
	_render()

func _network() -> void:
	_title("联机对战","MULTIPLAYER  /  DUEL ROOM","双人回合制  ·  每方最多三只灵兽")
	panel(34,183,641,548,CARD,RULE)
	label("对战阵容",59,201,340,55,30,INK,serif)
	hair(58,270,592)
	for i in Session.profile.team.size():
		var id: String = Session.profile.team[i]
		var p = Dex.species[id]
		var y: int = 289+i*110
		panel(60,y,77,77,Color(Dex.TINT[p.element]).lightened(.64))
		portrait(id,61,y+1,75)
		label(p.title,158,y+2,278,38,23,INK,bold)
		label("%s属性  /  LV. %02d" % [Dex.ELEMENTS[p.element],Session.profile.pets[id]],160,y+44,300,28,15,MUTE)
		label(["首发","后排左翼","后排右翼"][i],495,y+18,139,40,16,MUTE,sans,HORIZONTAL_ALIGNMENT_RIGHT)
	hair(58,624,592)
	button("调整阵容",59,654,169,49,_tab.bind("atlas"))
	button("五行规则",243,654,169,49,_open_rules)
	panel(696,183,548,548,CARD,RULE)
	var offline := Session.mode == "offline"
	label("房间连接" if offline else "对战房间",722,202,330,52,28,INK,serif)
	label("ENET  /  UDP",1044,213,173,32,12,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	hair(721,270,497)
	if offline:
		label("主机地址",724,297,258,31,16,MUTE)
		host_input = LineEdit.new()
		host_input.text = address
		host_input.placeholder_text = "127.0.0.1"
		host_input.add_theme_font_override("font",mono)
		host_input.add_theme_font_size_override("font_size",18)
		host_input.add_theme_stylebox_override("normal",box(Color("edf0e4"),RULE))
		host_input.add_theme_color_override("font_color",INK)
		host_input.text_changed.connect(func(t): address=t)
		place(host_input,723,341,320,46)
		label("UDP 端口",1061,297,155,31,16,MUTE)
		port_input = SpinBox.new()
		port_input.min_value = 1
		port_input.max_value = 65535
		port_input.value = port
		port_input.get_line_edit().add_theme_font_override("font",mono)
		port_input.get_line_edit().add_theme_stylebox_override("normal",box(Color("edf0e4"),RULE))
		port_input.get_line_edit().add_theme_color_override("font_color",INK)
		port_input.value_changed.connect(func(v): port=int(v))
		place(port_input,1060,341,157,46)
		paragraph("同一局域网中，一人创建房间，另一人输入房主地址加入。",723,405,492,77)
		button("创建房间",723,516,236,51,_host,true)
		button("加入房间",977,516,240,51,_join)
	else:
		var waiting: bool = Session.status != ""
		label(Session.status if waiting else ("已连接  ·  %d / 2 位训练师" % Session.lobby.get("count",0)),723,299,490,60,23,INK,bold)
		if Session.mode=="host":
			var ips := PackedStringArray()
			for ip in IP.get_local_addresses():
				if ip.contains(".") and not ip.begins_with("127.") and not ip.begins_with("169.254."):
					ips.append(ip)
			paragraph("房主地址  %s  /  UDP %d" % [", ".join(ips) if ips.size() else "127.0.0.1",Session.host_port],723,372,495,62)
		else:
			label("主机  %s  /  UDP %d" % [address,port],723,374,495,45,16,MUTE)
		var busy: bool = Session.lobby.get("busy",false)
		var names := PackedStringArray()
		for look in Session.lobby.get("travelers",{}).values():
			names.append(look.name)
		var readiness := "等待对方返回房间" if busy else "准备 %d/2" % Session.lobby.get("readies",0)
		paragraph("  ·  ".join(names)+"     /     "+readiness,723,438,493,57,16)
		button("取消准备" if Session.lobby.get("ready",false) else "准备对战",723,515,235,51,Session.command.bind("ready"),true,waiting or busy)
		button("退出房间",979,515,237,51,Session.leave)
	hair(722,624,495)
	label("双方准备后开战，每回合限时 45 秒。",723,649,494,50,15,MUTE)

func _host() -> void:
	if Session.host(port) != OK:
		_notice("建房失败，请检查端口是否已被占用。")

func _join() -> void:
	if address.strip_edges().is_empty() or Session.join(address.strip_edges(),port) != OK:
		_notice("加入失败，请检查房主地址和端口。")

func _battle(state: Dictionary) -> void:
	var side: int = state.side
	var enemy := 1-side
	var mine: Dictionary = state.teams[side][state.front[side]]
	var theirs: Dictionary = state.teams[enemy][state.front[enemy]]
	var done: bool = state.winner>=0
	_title("野外遭遇" if state.kind=="wild" else "灵契对决","BATTLEFIELD  /  TURN  %02d" % state.turn,"回合 %02d    ·    %s" % [state.turn,"战斗结束" if done else ("结算中" if animating else ("等待对方行动" if state.locked else "选择本回合指令"))])
	panel(34,183,810,548,Color("d4decc"),RULE)
	stage = STAGE.new()
	place(stage,35,184,808,546)
	stage.arena(state)
	_badge(52,201,theirs,"野生" if state.kind=="wild" else "对手",false)
	_badge(564,643,mine,"我方",true)
	button("五行规则",713,200,113,36,_open_rules)
	panel(865,183,379,548,CARD,RULE)
	label("战斗结果" if done else "回合指令",886,195,230,49,24,INK,serif)
	if state.kind=="duel" and not done:
		timer_label = label("",1148,201,73,36,14,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	hair(885,252,338)
	var locked: bool = state.locked or animating
	if done:
		var won: bool = state.winner==side
		label("缔契成功" if state.caught!="" else ("我方获胜" if won else "我方落败"),886,275,335,61,31,INK,serif)
		label("口粮 +3" if won else "调查记录已归档。",888,350,332,36,17,MUTE)
		button("返回原野" if state.kind=="wild" else "返回房间",885,415,337,50,Session.command.bind("done"),true)
	else:
		var moves = Dex.species[mine.id].skills
		for i in moves.size():
			var skill: Dictionary = Dex.skills[moves[i]]
			var detail := "回复 1 能量" if skill.cost==0 else "%s +%d  /  %d 能量" % [skill.bonus,skill.extra,skill.cost]
			button("%s    ·    %s" % [skill.title,detail],885,268+i*49,337,41,Session.command.bind("skill",moves[i]),i==0,locked or mine.energy<skill.cost)
		label("后排换位",886,370,178,29,15,MUTE,bold)
		var i_pos := 0
		for i in state.teams[side].size():
			if i==state.front[side]:
				continue
			var sub: Dictionary = state.teams[side][i]
			button(Dex.species[sub.id].title,885+i_pos*172,405,164,40,Session.command.bind("swap",str(i)),false,locked or sub.hp<=0)
			i_pos+=1
		if state.kind=="wild":
			button("投出契印",885,459,164,40,Session.command.bind("capture"),true,locked)
		button("撤离",1057,459,165,40,Session.command.bind("flee"),false,animating)
	hair(885,521,337)
	label("现场记录",885,529,260,36,18,INK,bold)
	var log_lines := PackedStringArray()
	for i in range(maxi(0,journal.size()-3),journal.size()):
		log_lines.append(journal[i])
	if log_lines.is_empty():
		log_lines.append("双方首发就位，等待行动。")
	var log_label := paragraph("\n".join(log_lines),886,571,335,143,14)
	log_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP

func _badge(x: int,y: int,pet: Dictionary,team: String,own: bool) -> void:
	panel(x,y,262,72,Color("f8f7eefe"),Color("adbba5"))
	label(team,x+12,y+6,44,25,13,Color("57715a") if own else Color("996343"),bold)
	label(Dex.species[pet.id].title,x+54,y+4,135,30,18,INK,bold)
	label("Lv.%d" % pet.level,x+199,y+8,51,23,13,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	panel(x+13,y+39,134,7,Color("d9dfcf"))
	panel(x+13,y+39,maxf(1.0,134.0*pet.hp/pet.max_hp),7,Color("689975"))
	label("%d/%d" % [pet.hp,pet.max_hp],x+153,y+30,96,25,13,INK,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	label("能量  %d / 3" % pet.energy,x+13,y+49,200,21,12,MUTE)

func _open_rules() -> void:
	show_rules = true
	_render()

func _close_rules() -> void:
	show_rules = false
	_render()

func _rules() -> void:
	var cover := ColorRect.new()
	cover.color = Color(0.08,0.15,0.11,0.55)
	place(cover,0,0,1280,800)
	panel(331,174,618,450,CARD,RULE,7)
	label("五行对战手册",361,194,549,63,32,INK,serif)
	hair(361,275,556)
	var lines := ["相克    金 → 木 → 土 → 水 → 火 → 金","克制时本系伤害 ×1.5，逆向受制时 ×0.75。","相生    金 → 水 → 木 → 火 → 土 → 金","换入相生属性时，新首发恢复最多 18% 体力。","冰、雷、暗、毒附伤在五行倍率计算后叠加。","换位先于攻击；同优先级按速度，平速随机。"]
	for i in lines.size():
		label(lines[i],363,287+i*37,553,33,16,INK if i in [0,2] else MUTE,bold if i in [0,2] else sans)
	button("合上手册",710,548,207,48,_close_rules,true)
