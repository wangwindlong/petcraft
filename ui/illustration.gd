extends Control
## Vector atlas marks, contour engraving and field diagrams in screen space.
var kind := ""
var ink := Color.WHITE
var paper := Color.TRANSPARENT

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var c := size * 0.5
	var r := minf(c.x,c.y)
	if kind == "plate":
		draw_rect(Rect2(Vector2.ZERO,size),Color("dbe2cd"))
		var center := Vector2(size.x*0.53,size.y*0.53)
		# Closed contour lines imitate engraved relief around the specimen.
		for i in range(5,23):
			var pts := PackedVector2Array()
			for j in 181:
				var a := TAU*j/180.0
				var radius := i*16.0 + sin(a*3.0+0.3)*12.0 + cos(a*5.0-i*0.08)*6.0
				pts.append(center + Vector2(cos(a)*radius*1.48,sin(a)*radius*0.88))
			draw_polyline(pts,Color(0.36,0.47,0.34,0.13),1,true)
		for i in 33:
			var xx := 18.0 + i*(size.x-36.0)/32.0
			draw_line(Vector2(xx,size.y-12),Vector2(xx,size.y-(18 if i%4==0 else 15)),Color("96a58c"),1)
		for pos in [Vector2(18,18),Vector2(size.x-18,18),Vector2(18,size.y-28),Vector2(size.x-18,size.y-28)]:
			draw_line(pos-Vector2(4,0),pos+Vector2(4,0),Color("788e77"),1)
			draw_line(pos-Vector2(0,4),pos+Vector2(0,4),Color("788e77"),1)
		return
	if paper.a > 0:
		draw_circle(c,r,paper,true,-1,true)
	match kind:
		"logo","compass":
			draw_arc(c,r*.79,0,TAU,72,ink,1.4,true)
			for i in 4:
				var a := i*PI/2 - PI/2
				var d := Vector2.from_angle(a)
				var s := d.orthogonal()
				draw_colored_polygon(PackedVector2Array([c+d*r*.98,c+s*r*.17,c+d*r*.2-s*r*.12]),ink)
			draw_circle(c,r*.105,ink)
		"leaf":
			draw_set_transform(c,-0.5)
			var p := PackedVector2Array()
			for i in 31:
				var t := PI*i/30
				p.append(Vector2(r*.45*sin(t),r*.8*cos(t)))
			for i in 31:
				var t := PI*i/30
				p.append(Vector2(-r*.45*sin(t),-r*.8*cos(t)))
			draw_colored_polygon(p,ink)
			draw_line(Vector2(0,-.5*r),Vector2(0,.85*r),paper if paper.a else Color("d9cb99"),1.6,true)
			draw_set_transform(Vector2.ZERO)
		"diamond":
			draw_polyline(PackedVector2Array([c+Vector2(0,-r*.75),c+Vector2(r*.58,0),c+Vector2(0,r*.75),c+Vector2(-r*.58,0),c+Vector2(0,-r*.75)]),ink,1.6,true)
			draw_circle(c,2,ink)
		"pulse":
			draw_polyline(PackedVector2Array([c+Vector2(-r*.8,0),c+Vector2(-r*.25,0),c+Vector2(0,-r*.66),c+Vector2(r*.15,r*.54),c+Vector2(r*.4,0),c+Vector2(r*.8,0)]),ink,1.8,true)
		"bolt":
			draw_colored_polygon(PackedVector2Array([c+Vector2(r*.18,-r*.82),c+Vector2(-r*.58,r*.12),c+Vector2(-r*.04,r*.12),c+Vector2(-r*.2,r*.82),c+Vector2(r*.6,-r*.18),c+Vector2(r*.06,-r*.18)]),ink)
