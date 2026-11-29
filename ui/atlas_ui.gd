extends Control
const MARK = preload("res://ui/illustration.gd")
const INK := Color("243f34")
const MUTE := Color("617165")
const PAGE := Color("f5f3e9")
const CARD := Color("fbfaf2")
const RULE := Color("cdd2c2")
const GOLD := Color("e0b868")
const DARK := Color("1d392f")
var surface: Control
var sans := SystemFont.new()
var bold := SystemFont.new()
var serif := SystemFont.new()
var mono := SystemFont.new()

func fonts() -> void:
	sans.font_names = PackedStringArray(["Noto Sans CJK SC","Microsoft YaHei","PingFang SC","Arial"])
	bold.font_names = sans.font_names
	bold.font_weight = 700
	serif.font_names = PackedStringArray(["Noto Serif CJK SC","Songti SC","SimSun","Georgia"])
	serif.font_weight = 700
	mono.font_names = PackedStringArray(["DejaVu Sans Mono","Consolas","Menlo","Noto Sans CJK SC"])

func place(node: Control,x: float,y: float,w: float,h: float,parent: Control = null) -> Control:
	(parent if parent else surface).add_child(node)
	node.position = Vector2(x,y)
	node.size = Vector2(w,h)
	return node

func box(color: Color, border := Color.TRANSPARENT, radius := 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.border_color = border
	style.set_border_width_all(1 if border.a > 0 else 0)
	return style

func panel(x: float,y: float,w: float,h: float,color: Color,border := Color.TRANSPARENT, radius := 4) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel",box(color,border,radius))
	place(p,x,y,w,h)
	return p

func label(value: String,x: float,y: float,w: float,h: float,font_size := 16,color := INK,face: Font = null,align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_color_override("font_color",color)
	l.add_theme_font_size_override("font_size",font_size)
	l.add_theme_font_override("font",face if face else sans)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(l,x,y,w,h)
	return l

func paragraph(value: String,x: float,y: float,w: float,h: float,font_size := 16) -> Label:
	var l := label("",x,y,w,h,font_size,MUTE)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = value
	l.size = Vector2(w,h)
	return l

func hair(x: float,y: float,w: float,h := 1.0,color := RULE) -> void:
	var line := ColorRect.new()
	line.color = color
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(line,x,y,w,h)

func mark(kind: String,x: float,y: float,w: float,h: float,ink: Color,paper := Color.TRANSPARENT):
	var m = MARK.new()
	m.kind = kind
	m.ink = ink
	m.paper = paper
	place(m,x,y,w,h)
	return m

func button(value: String,x: float,y: float,w: float,h: float,on_click: Callable,primary := false,disabled := false) -> Button:
	var b := Button.new()
	b.text = value
	b.disabled = disabled
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font",bold)
	b.add_theme_font_size_override("font_size",15)
	b.add_theme_stylebox_override("normal",box(INK if primary else CARD,INK if primary else RULE))
	b.add_theme_stylebox_override("hover",box(Color("385947") if primary else Color("e4eada"),Color("899f80")))
	b.add_theme_stylebox_override("pressed",box(Color("54755d"),INK))
	b.add_theme_stylebox_override("disabled",box(Color("e2e5d9"),RULE))
	b.add_theme_color_override("font_color",CARD if primary else INK)
	b.add_theme_color_override("font_hover_color",CARD if primary else INK)
	b.add_theme_color_override("font_disabled_color",Color("788376"))
	b.pressed.connect(on_click)
	place(b,x,y,w,h)
	return b

func hit(x: float,y: float,w: float,h: float,on_click: Callable,tip := "") -> Button:
	var b := Button.new()
	b.flat = true
	b.tooltip_text = tip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal","pressed","focus"]:
		b.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover",box(Color(0.3,0.43,0.31,0.09)))
	b.pressed.connect(on_click)
	place(b,x,y,w,h)
	return b

func portrait(id: String,x: float,y: float,s: float) -> void:
	var tex := TextureRect.new()
	tex.texture = Dex.species[id].portrait
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(tex,x,y,s,s)
