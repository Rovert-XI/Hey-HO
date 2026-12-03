extends Node

const SONIDO_CLIC: AudioStream = preload("res://Assets/musica/ui_click.wav")
const ESCENAS_CON_SONIDO: Array[String] = [
	"res://menus/splash.tscn",
	"res://menus/menu_principal.tscn",
	"res://menus/seleccion_nivel.tscn",
	"res://menus/opciones.tscn",
	"res://menus/creditos.tscn",
	"res://juego/pausa.tscn",
	"res://juego/resultado.tscn",
	"res://juego/tienda.tscn",
	"res://juego/final_reparacion.tscn",
]
const ESCENA_HUD := "res://juego/hud.tscn"

var _reproductor: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reproductor = AudioStreamPlayer.new()
	_reproductor.name = "ReproductorClick"
	_reproductor.stream = SONIDO_CLIC
	_reproductor.bus = "Master"
	add_child(_reproductor)
	get_tree().node_added.connect(_al_agregar_nodo)
	var escena := get_tree().current_scene
	if escena != null:
		_conectar_botones.call_deferred(escena)


func _al_agregar_nodo(nodo: Node) -> void:
	if nodo is BaseButton:
		call_deferred("_conectar_boton", nodo)


func _conectar_botones(nodo: Node) -> void:
	if nodo is BaseButton:
		_conectar_boton(nodo)
	for hijo in nodo.get_children():
		_conectar_botones(hijo)


func _conectar_boton(nodo: Node) -> void:
	if not is_instance_valid(nodo) or not nodo is BaseButton or not nodo.is_inside_tree():
		return
	var boton := nodo as BaseButton
	var escena: Node = boton.owner
	while escena != null and escena.scene_file_path.is_empty():
		escena = escena.get_parent()
	if escena == null:
		return
	var ruta := escena.scene_file_path
	if ruta == ESCENA_HUD:
		if boton.name != "BotonPausa":
			return
	elif not ESCENAS_CON_SONIDO.has(ruta):
		return
	var callback := Callable(self, "_reproducir_clic")
	if not boton.pressed.is_connected(callback):
		boton.pressed.connect(callback)


func _reproducir_clic() -> void:
	if _reproductor.playing:
		_reproductor.stop()
	_reproductor.play()
