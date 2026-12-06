@tool
extends CanvasLayer
class_name HudHerramientas

# Botón en el Inspector por si alguna vez quieres reconstruir los nodos desde cero.
@export var regenerar_nodos: bool = false:
	set(valor):
		if valor:
			_regenerar_desde_cero()
		regenerar_nodos = false

var _slots: Dictionary = {}
var _equipment_manager: EquipmentManager = null


func _ready() -> void:
	_asegurar_arbol_nodos()
	_vincular_slots_existentes()

	if Engine.is_editor_hint():
		_al_cambiar_item(EquipmentManager.TipoItem.RESORTERA)
	else:
		_conectar_equipment_manager()


# Crea la jerarquía real de nodos en el árbol de escena solo si aún no existe.
func _asegurar_arbol_nodos() -> void:
	if get_node_or_null("Raiz") != null:
		return

	var raiz := Control.new()
	raiz.name = "Raiz"
	raiz.set_anchors_preset(Control.PRESET_FULL_RECT)
	raiz.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_agregar_como_nodo_real(self, raiz)

	var panel := PanelContainer.new()
	panel.name = "PanelInventarioHerramientas"
	panel.position = Vector2(375.0, 558.0)
	panel.add_theme_stylebox_override(
		"panel",
		UITema.caja(Color(UITema.NOCHE, 0.82), Color(UITema.CELESTE, 0.45), 2, 18, 8, 8)
	)
	_agregar_como_nodo_real(raiz, panel)

	var fila := HBoxContainer.new()
	fila.name = "FilaInventarioHerramientas"
	fila.add_theme_constant_override("separation", 8)
	_agregar_como_nodo_real(panel, fila)

	_crear_slot_en_arbol(fila, "SlotResortera", "1", "")
	_crear_slot_en_arbol(fila, "SlotPiedra", "2", "∞")
	_crear_slot_en_arbol(fila, "SlotCana", "3", "")


# Construye cada slot con sus hijos visibles (Icono, Tecla y Contador) dentro del panel Scene.
func _crear_slot_en_arbol(padre: Control, nombre_slot: String, tecla: String, contador: String) -> void:
	var slot := PanelContainer.new()
	slot.name = nombre_slot
	slot.custom_minimum_size = Vector2(64.0, 64.0)
	_agregar_como_nodo_real(padre, slot)

	var lienzo := Control.new()
	lienzo.name = "Lienzo"
	lienzo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_agregar_como_nodo_real(slot, lienzo)

	var centrador := CenterContainer.new()
	centrador.name = "Centrador"
	centrador.set_anchors_preset(Control.PRESET_FULL_RECT)
	centrador.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_agregar_como_nodo_real(lienzo, centrador)

	var icono := TextureRect.new()
	icono.name = "Icono"
	icono.custom_minimum_size = Vector2(42.0, 42.0)
	icono.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icono.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icono.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icono.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_agregar_como_nodo_real(centrador, icono)

	var lbl_tecla := _crear_etiqueta_legible("Tecla", tecla, 14, Color("#f5d992"))
	lbl_tecla.position = Vector2(5.0, 2.0)
	_agregar_como_nodo_real(lienzo, lbl_tecla)

	if contador != "":
		var lbl_contador := _crear_etiqueta_legible("Contador", contador, 22, Color.WHITE)
		lbl_contador.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		lbl_contador.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		lbl_contador.grow_vertical = Control.GROW_DIRECTION_BEGIN
		lbl_contador.offset_right = -4.0
		lbl_contador.offset_bottom = -1.0
		_agregar_como_nodo_real(lienzo, lbl_contador)


# Asigna 'owner' en el editor para que los nodos aparezcan en el árbol izquierdo y se guarden en el .tscn.
func _agregar_como_nodo_real(padre: Node, hijo: Node) -> void:
	padre.add_child(hijo)
	if Engine.is_editor_hint() and is_inside_tree():
		var raiz_escena := get_tree().edited_scene_root
		if raiz_escena != null:
			hijo.owner = raiz_escena


func _crear_etiqueta_legible(nombre: String, texto: String, tamano: int, color: Color) -> Label:
	var etiqueta := Label.new()
	etiqueta.name = nombre
	etiqueta.text = texto
	etiqueta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	etiqueta.add_theme_font_size_override("font_size", tamano)
	etiqueta.add_theme_color_override("font_color", color)
	etiqueta.add_theme_color_override("font_outline_color", Color("#101a29"))
	etiqueta.add_theme_constant_override("outline_size", 5)
	return etiqueta


func _regenerar_desde_cero() -> void:
	var raiz_vieja := get_node_or_null("Raiz")
	if raiz_vieja != null:
		raiz_vieja.free()
	_asegurar_arbol_nodos()
	_vincular_slots_existentes()
	if Engine.is_editor_hint():
		_al_cambiar_item(EquipmentManager.TipoItem.RESORTERA)


# Conecta los 3 sl	ots reales del árbol con los clics del mouse y el cambio de herramienta.
func _vincular_slots_existentes() -> void:
	_slots.clear()
	var fila := get_node_or_null("Raiz/PanelInventarioHerramientas/FilaInventarioHerramientas")
	if fila == null:
		return

	var mapa := {
		EquipmentManager.TipoItem.RESORTERA: fila.get_node_or_null("SlotResortera") as PanelContainer,
		EquipmentManager.TipoItem.ROCA: fila.get_node_or_null("SlotPiedra") as PanelContainer,
		EquipmentManager.TipoItem.CANA_PESCAR: fila.get_node_or_null("SlotCana") as PanelContainer,
	}

	for tipo: int in mapa:
		var slot: PanelContainer = mapa[tipo]
		if slot == null:
			continue
		_slots[tipo] = slot
		_aplicar_estilo_slot(slot, false)
		if not Engine.is_editor_hint():
			slot.mouse_filter = Control.MOUSE_FILTER_STOP
			slot.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
					if is_instance_valid(_equipment_manager) and _equipment_manager.has_method("seleccionar_item"):
						_equipment_manager.seleccionar_item(tipo)
			)


func _conectar_equipment_manager() -> void:
	var escena := get_tree().current_scene
	if escena == null:
		return

	_equipment_manager = escena.find_child("EquipmentManager", true, false) as EquipmentManager
	if _equipment_manager != null:
		if not _equipment_manager.item_cambiado.is_connected(_al_cambiar_item):
			_equipment_manager.item_cambiado.connect(_al_cambiar_item)
		_al_cambiar_item(_equipment_manager.item_actual)


func _al_cambiar_item(item_activo: int) -> void:
	for tipo: int in _slots:
		var slot := _slots[tipo] as PanelContainer
		if is_instance_valid(slot):
			_aplicar_estilo_slot(slot, tipo == item_activo)


func _aplicar_estilo_slot(slot: PanelContainer, activo: bool) -> void:
	var estilo := UITema.caja(
		Color(UITema.NOCHE, 0.85 if activo else 0.66),
		Color("#f5d992") if activo else Color(UITema.CELESTE, 0.35),
		3 if activo else 1,
		14,
		2,
		2
	)
	estilo.shadow_color = Color("#f5d992", 0.45) if activo else Color(0.0, 0.0, 0.0, 0.0)
	estilo.shadow_size = 7 if activo else 0
	estilo.shadow_offset = Vector2(0.0, 1.0)
	slot.add_theme_stylebox_override("panel", estilo)
