extends "res://ui/atlas_ui.gd"
signal saved
const LOOK = preload("res://core/appearance.gd")
const STAGE = preload("res://presentation/stage.gd")
var draft := {}
var stage
var choices := {}
var swatches := {}
var input_name: LineEdit
var feedback: Label

func _ready() -> void:
	fonts()
	surface=Control.new()
	add_child(surface)
	surface.size = Vector2(1280,666)
	draft = LOOK.normalize(Session.avatar)
	label("训练师工坊",34,8,500,62,38,INK,serif)
	label("TRAVELER  /  FIELD REGISTRY",37,69,450,25,12,MUTE,mono)
	panel(34,108,588,543,CARD,RULE)
	var clipping := Control.new()
	clipping.clip_contents=true
	clipping.mouse_filter=Control.MOUSE_FILTER_IGNORE
	place(clipping,35,109,586,471)
	var plate=mark("plate",0,0,586,471,INK)
	plate.reparent(clipping,false)
	stage=STAGE.new()
	place(stage,36,115,584,460)
	stage.fitting_room(draft)
	label("训练师肖像",56,125,153,34,17,INK,bold)
	label("拖动旋转  ·  滚轮缩放",55,535,215,33,13,INK)
	hair(34,580,588)
	label("远行调查服",55,590,270,48,24,INK,serif)
	label("FIELD UNIFORM",413,601,185,27,12,MUTE,mono,HORIZONTAL_ALIGNMENT_RIGHT)
	panel(643,108,601,543,CARD,RULE)
	label("角色资料",666,119,190,42,23,INK,serif)
	label("姓名",667,172,62,34,15,MUTE)
	input_name=LineEdit.new()
	input_name.text=draft.name
	input_name.max_length=12
	input_name.add_theme_font_override("font",sans)
	input_name.add_theme_font_size_override("font_size",17)
	input_name.add_theme_color_override("font_color",INK)
	input_name.add_theme_stylebox_override("normal",box(Color("eef0e4"),RULE))
	input_name.text_changed.connect(func(t): draft.name=t)
	place(input_name,749,170,467,39)
	var fields := [["gender","性别"],["hair","发型"],["face","脸型"],["height","身高"],["build","体型"]]
	for i in fields.size():
		var key: String = fields[i][0]
		var y := 225+i*46
		label(fields[i][1],667,y,80,36,16,INK,bold)
		button("‹",802,y,45,35,_cycle.bind(key,-1))
		choices[key]=label("",855,y,307,35,16,INK,sans,HORIZONTAL_ALIGNMENT_CENTER)
		button("›",1171,y,45,35,_cycle.bind(key,1))
	hair(666,460,550)
	for i in 3:
		var key: String = ["skin","hair_color","coat"][i]
		var x := 668+i*184
		label(["肤色","发色","外套"][i],x,470,161,30,15,INK,bold)
		var group := []
		for j in LOOK.COLORS[key].size():
			var sample := panel(x+j*39,509,32,30,Color(LOOK.COLORS[key][j]),RULE)
			group.append(sample)
			hit(x+j*39,509,32,30,_color.bind(key,j))
		swatches[key]=group
	feedback=label("",667,559,280,33,14,MUTE)
	button("保存并进入原野",935,581,281,47,_save,true)
	_update()

func _cycle(key: String,delta: int) -> void:
	draft[key]=posmod(int(draft[key])+delta,LOOK.OPTIONS[key].size())
	_update()

func _color(key: String,index: int) -> void:
	draft[key]=index
	_update()

func _update() -> void:
	stage.inspected.configure(draft)
	for key in choices:
		choices[key].text=LOOK.OPTIONS[key][draft[key]]
	for key in swatches:
		for i in swatches[key].size():
			var style := box(Color(LOOK.COLORS[key][i]),INK if draft[key]==i else RULE,4)
			style.set_border_width_all(3 if draft[key]==i else 1)
			swatches[key][i].add_theme_stylebox_override("panel",style)

func _save() -> void:
	if draft.name.strip_edges().is_empty():
		feedback.text="请为训练师取一个名字。"
		input_name.grab_focus()
		return
	if not Session.dress(draft):
		feedback.text="档案写入失败，请重试。"
		return
	saved.emit()
