extends Node

const ELEMENTS := {"metal":"金", "wood":"木", "water":"水", "fire":"火", "earth":"土"}
const OVERCOMES := {"metal":"wood", "wood":"earth", "earth":"water", "water":"fire", "fire":"metal"}
const NOURISHES := {"metal":"water", "water":"wood", "wood":"fire", "fire":"earth", "earth":"metal"}
const TINT := {"metal":"d6a747", "wood":"87a778", "water":"6b9ea3", "fire":"d78463", "earth":"bd9e72"}
var order: Array = []
const SKILL_DATA = preload("res://data/skills.json")
var species := {}
var skills: Dictionary

func _ready() -> void:
	species = load_species()
	order = species.keys()
	order.sort_custom(func(a,b): return species[a].index < species[b].index)
	skills = SKILL_DATA.data

static func load_species() -> Dictionary:
	var entries := {}
	for file in ResourceLoader.list_directory("res://data/species"):
		if file.ends_with(".tres"):
			var item = load("res://data/species/" + file)
			entries[item.id] = item
	return entries

func stats(id: String, level: int) -> Dictionary:
	var pet = species[id]
	return {"hp":pet.hp + 6 * (level - 1), "attack":pet.attack + 2 * (level - 1), "speed":pet.speed + level - 1}

func multiplier(source: String, target: String) -> float:
	if OVERCOMES[source] == target:
		return 1.5
	if OVERCOMES[target] == source:
		return 0.75
	return 1.0
