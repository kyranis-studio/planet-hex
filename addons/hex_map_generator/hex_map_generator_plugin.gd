@tool
extends EditorPlugin

const ProceduralHexMap := preload("res://addons/hex_map_generator/procedural_hex_map.gd")
const Icon := preload("res://icon.svg")


func _enter_tree() -> void:
	add_custom_type("ProceduralHexMap", "Node3D", ProceduralHexMap, Icon)


func _exit_tree() -> void:
	remove_custom_type("ProceduralHexMap")
