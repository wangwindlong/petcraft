extends RefCounted

const CAP := 20
var folder := "user://keepers/"

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(folder)

func get_profile(key: String) -> Dictionary:
	var path := folder + key.sha256_text() + ".json"
	if FileAccess.file_exists(path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary and data.has_all(["pets","team","food"]):
			# JSON numbers load as floats; restore gameplay integer types.
			data.food = int(data.food)
			for id in data.pets:
				data.pets[id] = int(data.pets[id])
			return data
	return {"pets":{"bee":1,"bat":1,"gobot":1}, "team":["bee","bat","gobot"], "food":5}

func save(key: String, profile: Dictionary) -> bool:
	var path := folder + key.sha256_text() + ".json"
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(profile))
	file.close()
	return DirAccess.rename_absolute(path + ".tmp", path) == OK

func train(profile: Dictionary, id: String) -> bool:
	if not profile.pets.has(id) or profile.food < 2 or profile.pets[id] >= CAP:
		return false
	profile.food -= 2
	profile.pets[id] += 1
	return true

func edit_team(profile: Dictionary, id: String, action: String) -> bool:
	var team: Array = profile.team
	if not profile.pets.has(id):
		return false
	match action:
		"add":
			if id in team or team.size() >= 3:
				return false
			team.append(id)
		"remove":
			if id not in team or team.size() == 1:
				return false
			team.erase(id)
		"lead":
			if id not in team:
				return false
			team.erase(id)
			team.push_front(id)
		_:
			return false
	return true
