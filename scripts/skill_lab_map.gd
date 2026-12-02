extends Control
const Geometry = preload("res://scripts/skill_geometry.gd")
var skill: Dictionary = {}
var read_only := false
var origin := Vector2(-6,0)
var target := Vector2(0,0)
var dummies: Array[Vector2] = []
var hp: Array[int] = []
var selected := 0
var tint := Color("d95757")
var scale_m := 10.0
signal target_changed
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE if read_only else Control.MOUSE_FILTER_STOP
	reset_dummies()
	resized.connect(queue_redraw)
func reset_dummies(single := false) -> void:
	dummies.assign([Vector2(0,0)] if single else [Vector2(0,0),Vector2(1.5,1),Vector2(-1.5,-1),Vector2(3,-2),Vector2(-3,2),Vector2(5,0)])
	hp.clear()
	for point in dummies: hp.append(1000)
	selected = 0
	target = dummies[0]
	queue_redraw()
func _screen(p: Vector2) -> Vector2:
	return size*0.5+p*scale_m
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("142332"))
	scale_m = maxf(3.0,minf(size.x/44.0,size.y/42.0))
	for i in range(-25,26):
		var x := _screen(Vector2(i,0)).x
		var y := _screen(Vector2(0,i)).y
		draw_line(Vector2(x,0),Vector2(x,size.y),Color("294052"),1)
		draw_line(Vector2(0,y),Vector2(size.x,y),Color("294052"),1)
	if skill.is_empty(): return
	var reach: float = float(skill.range)
	var radius: float = float(skill.radius)
	var a := _screen(origin)
	var b := _screen(target)
	var dir := (target-origin).normalized()
	if dir.is_zero_approx(): dir = Vector2.RIGHT
	draw_circle(a,reach*scale_m,Color(tint,0.08))
	draw_arc(a,reach*scale_m,0,TAU,96,tint,2,true)
	var area := Color(0.98,0.63,0.20,0.28)
	if radius > 0:
		match str(skill.get("shape","circle")):
			"cone":
				var points := PackedVector2Array([a])
				var half_angle := deg_to_rad(float(skill.get("angle",90))*0.5)
				for i in range(33):
					points.append(a+dir.rotated(lerpf(-half_angle,half_angle,float(i)/32))*reach*scale_m)
				draw_colored_polygon(points,area)
			"line":
				var n := dir.orthogonal()*radius*scale_m
				var end := a+dir*reach*scale_m
				draw_colored_polygon(PackedVector2Array([a+n,end+n,end-n,a-n]),area)
			_:
				var center := a if skill.get("center","target") == "self" else b
				draw_circle(center,radius*scale_m,area)
				draw_arc(center,radius*scale_m,0,TAU,64,Color("f0ab47"),2,true)
	draw_line(a,b,tint,2,true)
	draw_circle(a,8,tint)
	for i in range(dummies.size()):
		var hit := Geometry.contains(skill,origin,target,dummies[i],i == selected) and origin.distance_to(target)<=reach
		var pos := _screen(dummies[i])
		draw_circle(pos,7,Color("d95b63") if hit and hp[i]>0 else Color("667a8b"))
		if i == selected: draw_arc(pos,11,0,TAU,32,Color.WHITE,2,true)
		if not read_only:
			draw_rect(Rect2(pos+Vector2(-12,-17),Vector2(24,4)),Color("263747"))
			draw_rect(Rect2(pos+Vector2(-12,-17),Vector2(24*float(hp[i])/1000.0,4)),Color("59c28b"))
	draw_string(LocaleUI.font,Vector2(10,20),tr("ตาราง: 1 ม. - เป้าหมาย: %.1f ม.") % origin.distance_to(target),HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
func _gui_input(event: InputEvent) -> void:
	if read_only: return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		_pick(event.position)
	elif event is InputEventScreenTouch and event.pressed:
		_pick(event.position)
func _pick(point: Vector2) -> void:
	var world := (point-size*0.5)/scale_m
	var nearest := 1.0
	for i in range(dummies.size()):
		var distance := world.distance_to(dummies[i])
		if distance < nearest:
			nearest = distance
			selected = i
	if nearest >= 1.0:
		dummies[selected] = world
	target = dummies[selected]
	target_changed.emit()
	queue_redraw()
func cast() -> int:
	if read_only: return -1
	if origin.distance_to(target) > float(skill.range): return -1
	var count := 0
	for i in range(dummies.size()):
		if hp[i]>0 and Geometry.contains(skill,origin,target,dummies[i],i==selected):
			hp[i] = maxi(0,hp[i]-roundi(100*float(skill.power))*int(skill.get("hits",1)))
			count += 1
	queue_redraw()
	return count
