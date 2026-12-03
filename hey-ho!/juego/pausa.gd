class_name MenuPausa
extends Control
## Menú de pausa del nivel.

signal continuar
signal reiniciar
signal volver_al_menu

const ESCENA_OPCIONES: PackedScene = preload("res://menus/opciones.tscn")

@onready var boton_continuar: Button = %BotonContinuar
@onready var boton_opciones: Button = %BotonOpciones
@onready var boton_reiniciar: Button = %BotonReiniciar
@onready var boton_menu: Button = %BotonMenu

var opciones_abiertas := false
var _opciones: Control
var _capa_opciones: CanvasLayer


func _ready() -> void:
	boton_continuar.pressed.connect(func() -> void: continuar.emit())
	boton_opciones.pressed.connect(_abrir_opciones)
	boton_reiniciar.pressed.connect(func() -> void: reiniciar.emit())
	boton_menu.pressed.connect(func() -> void: volver_al_menu.emit())
	_opciones = ESCENA_OPCIONES.instantiate() as Control
	_opciones.set("devolver_a_pausa", true)
	_opciones.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(_opciones)
	_capa_opciones = _opciones.get_node("CanvasLayer") as CanvasLayer
	_capa_opciones.layer = 21
	_capa_opciones.hide()
	_opciones.hide()
	_opciones.connect("volver_a_pausa", _cerrar_opciones)


func mostrar_menu() -> void:
	show()
	boton_continuar.grab_focus()


func _abrir_opciones() -> void:
	opciones_abiertas = true
	hide()
	_opciones.process_mode = Node.PROCESS_MODE_ALWAYS
	_opciones.show()
	_capa_opciones.show()
	_opciones.call("enfocar_primera_opcion")


func _cerrar_opciones() -> void:
	_capa_opciones.hide()
	_opciones.hide()
	_opciones.process_mode = Node.PROCESS_MODE_DISABLED
	opciones_abiertas = false
	show()
	boton_opciones.grab_focus()
