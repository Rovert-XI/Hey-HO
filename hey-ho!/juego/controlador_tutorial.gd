class_name ControladorTutorial
extends Node
## Pone en el nivel un botón "? Cómo jugar" (abajo a la derecha) y la tecla F1 para abrir el video tutorial.
## Lo crea ControladorSogas junto con el resto de lo mío; no hace falta tocar el HUD ni el menú de pausa.
## Si más adelante lo quieren dentro del HUD o del menú de pausa, basta con llamar PantallaTutorial.abrir(self).

var _boton: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var capa := CanvasLayer.new()
	capa.layer = 12
	capa.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(capa)
	_boton = Button.new()
	_boton.text = "?  Cómo jugar"
	_boton.focus_mode = Control.FOCUS_NONE                 # que ni el Espacio ni las flechas lo activen jugando
	_boton.custom_minimum_size = Vector2(130, 32)
	_boton.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_boton.position = Vector2(-146, -78)
	_boton.pressed.connect(_abrir)
	capa.add_child(_boton)


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F1:
		_abrir()
		get_viewport().set_input_as_handled()


func _abrir() -> void:
	if get_tree().paused:
		return
	PantallaTutorial.abrir(self)
