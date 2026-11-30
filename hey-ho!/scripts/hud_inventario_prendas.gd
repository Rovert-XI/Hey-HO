extends CanvasLayer
class_name HudInventarioPrendas

const ESTADOS_ORDEN: Array[PrendaProyectil.EstadoPrenda] = [
	PrendaProyectil.EstadoPrenda.SUCIA,
	PrendaProyectil.EstadoPrenda.LAVADA,
	PrendaProyectil.EstadoPrenda.SECA
]

var estado_activo: int = -1
var _conteos := {
	PrendaProyectil.EstadoPrenda.SUCIA: 0,
	PrendaProyectil.EstadoPrenda.LAVADA: 0,
	PrendaProyectil.EstadoPrenda.SECA: 0
}

var _paneles := {}
var _labels_cantidad := {}
var _estilos_normal := {}
var _estilos_activo := {}

@onready var _panel_sucia: PanelContainer = %PanelSucia
@onready var _panel_lavada: PanelContainer = %PanelLavada
@onready var _panel_seca: PanelContainer = %PanelSeca
@onready var _cantidad_sucia: Label = %CantidadSucia
@onready var _cantidad_lavada: Label = %CantidadLavada
@onready var _cantidad_seca: Label = %CantidadSeca


func _ready() -> void:
	layer = 11
	_preparar_interfaz()
	_refrescar_visual()


func actualizar_conteos(
	sucia: int,
	lavada: int,
	seca: int,
	objetivo: int = -1
) -> void:
	_conteos[PrendaProyectil.EstadoPrenda.SUCIA] = maxi(0, sucia)
	_conteos[PrendaProyectil.EstadoPrenda.LAVADA] = maxi(0, lavada)
	_conteos[PrendaProyectil.EstadoPrenda.SECA] = maxi(0, seca)
	estado_activo = objetivo
	_refrescar_visual()


func _preparar_interfaz() -> void:
	_paneles[PrendaProyectil.EstadoPrenda.SUCIA] = _panel_sucia
	_paneles[PrendaProyectil.EstadoPrenda.LAVADA] = _panel_lavada
	_paneles[PrendaProyectil.EstadoPrenda.SECA] = _panel_seca
	_labels_cantidad[PrendaProyectil.EstadoPrenda.SUCIA] = _cantidad_sucia
	_labels_cantidad[PrendaProyectil.EstadoPrenda.LAVADA] = _cantidad_lavada
	_labels_cantidad[PrendaProyectil.EstadoPrenda.SECA] = _cantidad_seca

	for estado in ESTADOS_ORDEN:
		var estilo_normal := UITema.caja(
			Color(UITema.NOCHE, 0.66),
			Color(UITema.CELESTE, 0.32),
			1,
			14,
			4,
			4
		)
		var estilo_activo := UITema.caja(
			Color(UITema.NOCHE, 0.66),
			Color(UITema.CREMA, 0.9),
			1,
			14,
			4,
			4
		)
		estilo_activo.shadow_color = Color(0, 0, 0, 0.3)
		estilo_activo.shadow_size = 3
		estilo_activo.shadow_offset = Vector2(0, 1)

		_estilos_normal[estado] = estilo_normal
		_estilos_activo[estado] = estilo_activo
		var panel := _paneles[estado] as PanelContainer
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_theme_stylebox_override("panel", estilo_normal)


func _refrescar_visual() -> void:
	for estado in ESTADOS_ORDEN:
		if not _paneles.has(estado):
			continue
		var panel: PanelContainer = _paneles[estado]
		var etiqueta: Label = _labels_cantidad[estado]
		etiqueta.text = str(_conteos[estado])
		panel.add_theme_stylebox_override(
			"panel",
			_estilos_activo[estado] if estado == estado_activo else _estilos_normal[estado]
		)
		panel.modulate = Color.WHITE
