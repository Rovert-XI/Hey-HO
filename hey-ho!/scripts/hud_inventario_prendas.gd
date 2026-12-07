@tool
extends CanvasLayer
class_name HudInventarioPrendas

const ESTADO_SUCIA := 0
const ESTADO_LAVADA := 1
const ESTADO_SECA := 2

const ESTADOS_ORDEN: Array[int] = [
	ESTADO_SUCIA,
	ESTADO_LAVADA,
	ESTADO_SECA
]

const COLORES_ICONO := {
	ESTADO_SUCIA: Color(0.72, 0.50, 0.28, 1.0),   # Café (ropa sucia)
	ESTADO_LAVADA: Color(0.36, 0.78, 1.0, 1.0),   # Azul (ropa mojada)
	ESTADO_SECA: Color(1.0, 1.0, 1.0, 1.0)        # Blanco (ropa limpia)
}

const COLORES_BORDE_ACTIVO := {
	ESTADO_SUCIA: Color("#eab168"),
	ESTADO_LAVADA: Color("#5cc8ff"),
	ESTADO_SECA: Color("#f5f5ef")
}

var estado_activo: int = -1
var _conteos := {
	ESTADO_SUCIA: 0,
	ESTADO_LAVADA: 0,
	ESTADO_SECA: 0
}

var _paneles := {}
var _iconos := {}
var _labels_cantidad := {}
var _estilos_normal := {}
var _estilos_activo := {}

@onready var _panel_contenedor: PanelContainer = get_node_or_null("Raiz/PanelInventarioPrendas") as PanelContainer
@onready var _fila: HBoxContainer = get_node_or_null("Raiz/PanelInventarioPrendas/FilaInventarioPrendas") as HBoxContainer
@onready var _panel_sucia: PanelContainer = get_node_or_null("Raiz/PanelInventarioPrendas/FilaInventarioPrendas/PanelSucia") as PanelContainer
@onready var _panel_lavada: PanelContainer = get_node_or_null("Raiz/PanelInventarioPrendas/FilaInventarioPrendas/PanelLavada") as PanelContainer
@onready var _panel_seca: PanelContainer = get_node_or_null("Raiz/PanelInventarioPrendas/FilaInventarioPrendas/PanelSeca") as PanelContainer
@onready var _cantidad_sucia: Label = get_node_or_null("Raiz/PanelInventarioPrendas/FilaInventarioPrendas/PanelSucia/ContenidoSucia/CantidadSucia") as Label
@onready var _cantidad_lavada: Label = get_node_or_null("Raiz/PanelInventarioPrendas/FilaInventarioPrendas/PanelLavada/ContenidoLavada/CantidadLavada") as Label
@onready var _cantidad_seca: Label = get_node_or_null("Raiz/PanelInventarioPrendas/FilaInventarioPrendas/PanelSeca/ContenidoSeca/CantidadSeca") as Label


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
	_conteos[ESTADO_SUCIA] = maxi(0, sucia)
	_conteos[ESTADO_LAVADA] = maxi(0, lavada)
	_conteos[ESTADO_SECA] = maxi(0, seca)
	estado_activo = objetivo
	_refrescar_visual()


func _crear_caja(
	fondo: Color,
	borde: Color,
	grosor_borde: int,
	radio_esquina: int,
	margen_h: int,
	margen_v: int
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fondo
	sb.border_color = borde
	sb.set_border_width_all(grosor_borde)
	sb.set_corner_radius_all(radio_esquina)
	sb.content_margin_left = margen_h
	sb.content_margin_right = margen_h
	sb.content_margin_top = margen_v
	sb.content_margin_bottom = margen_v
	return sb


func _preparar_interfaz() -> void:
	if _panel_sucia == null or _panel_lavada == null or _panel_seca == null:
		return

	var color_noche := Color("#0d1522")
	var color_celeste := Color("#6ec6ff")

	if _fila != null:
		_fila.alignment = BoxContainer.ALIGNMENT_CENTER
		_fila.add_theme_constant_override("separation", 7)

	if _panel_contenedor != null:
		_panel_contenedor.custom_minimum_size = Vector2.ZERO
		_panel_contenedor.add_theme_stylebox_override(
			"panel",
			_crear_caja(Color(color_noche, 0.72), Color(color_celeste, 0.35), 2, 16, 8, 8)
		)
		# Separa la barra 28 px a la derecha del centro (lejos de las herramientas)
		# y ajusta el marco exterior exactamente al ancho de los 3 cuadros (216 x 70).
		_panel_contenedor.offset_left = 28.0
		_panel_contenedor.offset_right = 244.0
		_panel_contenedor.offset_bottom = -16.0
		_panel_contenedor.offset_top = -86.0

	_paneles[ESTADO_SUCIA] = _panel_sucia
	_paneles[ESTADO_LAVADA] = _panel_lavada
	_paneles[ESTADO_SECA] = _panel_seca

	_labels_cantidad[ESTADO_SUCIA] = _cantidad_sucia
	_labels_cantidad[ESTADO_LAVADA] = _cantidad_lavada
	_labels_cantidad[ESTADO_SECA] = _cantidad_seca

	_iconos[ESTADO_SUCIA] = _panel_sucia.get_node_or_null("ContenidoSucia/Icono") as TextureRect
	_iconos[ESTADO_LAVADA] = _panel_lavada.get_node_or_null("ContenidoLavada/Icono") as TextureRect
	_iconos[ESTADO_SECA] = _panel_seca.get_node_or_null("ContenidoSeca/Icono") as TextureRect

	var icono_seca := _iconos[ESTADO_SECA] as TextureRect
	if icono_seca != null and icono_seca.texture != null:
		for estado in ESTADOS_ORDEN:
			var tr := _iconos[estado] as TextureRect
			if tr != null:
				tr.texture = icono_seca.texture

	for estado in ESTADOS_ORDEN:
		var color_borde: Color = COLORES_BORDE_ACTIVO[estado]
		var estilo_normal := _crear_caja(
			Color(color_noche, 0.72),
			Color(color_celeste, 0.35),
			2,
			12,
			4,
			4
		)
		var estilo_activo := _crear_caja(
			Color(color_noche, 0.88),
			color_borde,
			3,
			12,
			4,
			4
		)
		estilo_activo.shadow_color = Color(color_borde, 0.45)
		estilo_activo.shadow_size = 8
		estilo_activo.shadow_offset = Vector2(0, 1)

		_estilos_normal[estado] = estilo_normal
		_estilos_activo[estado] = estilo_activo

		var panel := _paneles[estado] as PanelContainer
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.custom_minimum_size = Vector2(62, 54)
		panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		panel.add_theme_stylebox_override("panel", estilo_normal)

		var contenido := panel.get_child(0) as Control
		if contenido != null:
			contenido.custom_minimum_size = Vector2(54, 46)

		var icono := _iconos[estado] as TextureRect
		if icono != null:
			icono.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icono.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icono.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icono.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			icono.offset_left = 6
			icono.offset_top = 4
			icono.offset_right = -8
			icono.offset_bottom = -6
			icono.pivot_offset = Vector2(20, 18)

		var etiqueta := _labels_cantidad[estado] as Label
		if etiqueta != null:
			etiqueta.mouse_filter = Control.MOUSE_FILTER_IGNORE
			etiqueta.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
			etiqueta.offset_left = -30
			etiqueta.offset_top = -22
			etiqueta.offset_right = -3
			etiqueta.offset_bottom = 0
			etiqueta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			etiqueta.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			etiqueta.add_theme_font_size_override("font_size", 17)
			etiqueta.add_theme_color_override("font_color", Color(0.98, 0.98, 0.96, 1.0))
			etiqueta.add_theme_color_override("font_outline_color", Color(0.05, 0.07, 0.11, 0.95))
			etiqueta.add_theme_constant_override("outline_size", 4)


func _refrescar_visual() -> void:
	for estado in ESTADOS_ORDEN:
		if not _paneles.has(estado):
			continue

		var cantidad: int = _conteos[estado]
		var es_objetivo: bool = (estado == estado_activo)
		var panel: PanelContainer = _paneles[estado]
		var etiqueta: Label = _labels_cantidad[estado]
		var icono := _iconos[estado] as TextureRect

		etiqueta.text = str(cantidad)
		panel.add_theme_stylebox_override(
			"panel",
			_estilos_activo[estado] if es_objetivo else _estilos_normal[estado]
		)
		panel.modulate = Color.WHITE

		if icono != null:
			var tinte: Color = COLORES_ICONO[estado]
			# En el editor se muestran nítidos; en juego se atenúan si el contador está en 0.
			tinte.a = 1.0 if (Engine.is_editor_hint() or cantidad > 0) else 0.35
			icono.modulate = tinte
			icono.scale = Vector2(1.08, 1.08) if (es_objetivo and cantidad > 0) else Vector2.ONE

		etiqueta.modulate = Color(1.0, 1.0, 1.0, 1.0 if (Engine.is_editor_hint() or cantidad > 0) else 0.55)
