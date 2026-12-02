extends RefCounted
## Shared ground-plane hit test for the lab and offline game.
static func contains(skill: Dictionary, origin: Vector2, target: Vector2, candidate: Vector2, is_target: bool) -> bool:
	if float(skill.get("radius",0)) <= 0.0:
		return is_target
	var reach: float = float(skill.get("range",3))
	var radius: float = float(skill.radius)
	var direction := (target-origin).normalized()
	if direction.is_zero_approx(): direction = Vector2.RIGHT
	match str(skill.get("shape","circle")):
		"cone":
			var delta := candidate-origin
			return delta.length() <= reach and (delta.is_zero_approx() or direction.dot(delta.normalized()) >= cos(deg_to_rad(float(skill.get("angle",90))*0.5)))
		"line":
			var delta := candidate-origin
			var along := delta.dot(direction)
			return along >= 0.0 and along <= reach and absf(delta.cross(direction)) <= radius
		_:
			var center := origin if skill.get("center","target") == "self" else target
			return candidate.distance_to(center) <= radius
