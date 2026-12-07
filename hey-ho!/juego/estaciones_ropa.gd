class_name EstacionesRopa
extends Node3D
## LAVADORA (izquierda) y TENDEDERO (derecha) del nivel.
##
## El recorrido de una prenda:
##   sucia --lanzar a la izquierda--> lavadora (6 s) --jalar con E 1 s--> lavada (vuelve a la munición)
##   lavada --lanzar a la derecha--> tendedero (15 s) --jalar con E 1 s si ya está seca--> seca --> despacho
##
## El ESTADO de cada prenda (sucia/lavada/seca) lo trae la cola de munición de Isabella
## (PrendaProyectil.EstadoPrenda); el controlador se lo pasa a recibir_en_lavadora / recibir_en_tendedero.
##
## Si la estación está llena (o la prenda va al sitio equivocado) cae al agua: hay 8 s para
## rescatarla con F mantenida 2 s; si no, se pierde.
##
## Esta clase NO lee teclas ni sabe dónde está el jugador: el NivelControlador la maneja con los
## métodos públicos (recibir_*, jalar, rescatar, entregar). Por eso se puede probar sin abrir el juego.

# ---------------------------------------------------------------- Señales (otros scripts se enganchan a ellas)
signal prenda_lavando(slot: int)           # entró una prenda a la lavadora
signal prenda_lavada(slot: int)            # terminó el lavado (destello verde)
signal prenda_tendida(gancho: int)         # entró al tendedero (aquí arranca el reloj del loro)
signal prenda_seca(gancho: int)            # ya se puede sacar del tendedero
signal prenda_retirada(gancho: int)        # el jugador la sacó del tendedero (o se la robaron)
signal prenda_al_agua(estado: int)         # cayó al agua (estado: 0 sucia, 1 lavada, 2 seca)
signal prenda_rescatada(estado: int)
signal prenda_perdida(estado: int)         # pasaron los 8 s sin rescatarla
signal mano_cambio(secas: int)             # cambió cuántas prendas secas lleva el pirata para el despacho

# ---------------------------------------------------------------- Números del juego (del documento de concepto)
const CAPACIDAD_LAVADORA := 2
const GANCHOS := 3
const T_LAVADO := 6.0                      # segundos que lava la lavadora
const T_SECADO := 15.0                     # segundos que tarda en secarse en el tendedero
const T_RESCATE := 8.0                     # segundos que dura el anillo en el agua
const HOLD_JALAR := 1.0                    # E mantenida para recoger una prenda
const HOLD_RESCATE := 2.0                  # F mantenida para rescatar del agua

# Colores: sucia = marrón, mojada = oscura, seca = crema, lista = verde.
const COLOR_SUCIA := Color("8B5A2B")
const COLOR_MOJADA := Color(0.18, 0.2, 0.3)
const COLOR_LAVADA := Color(0.35, 0.72, 0.95)
const COLOR_SECA := Color("F2E6C8")
const COLOR_LISTO := Color("6FCF6F")

# Estados de la prenda: son los mismos números del enum PrendaProyectil.EstadoPrenda de Isabella.
const SUCIA := 0
const LAVADA := 1
const SECA := 2

# ---------------------------------------------------------------- Dónde se dibujan (se pueden mover en el Inspector)
@export var pos_lavadora: Array[Vector3] = [Vector3(2.06, 0.75, -2.9), Vector3(3.98, 0.75, -2.9)]
@export var pos_ganchos: Array[Vector3] = [Vector3(5, 0.35, 2.9), Vector3(6, 0.35, 2.9), Vector3(7, 0.35, 2.9)]
@export var pos_agua_lavadora := Vector3(1.2, 0.06, -1.6)
@export var pos_agua_tendedero := Vector3(6.0, 0.06, 3.9)
@export var altura_superficie_agua := 0.06
## Para demos: 2.0 = lavar y secar al doble de rápido (no cambia los tiempos de rescate ni de jalar).
@export var velocidad_proceso := 1.0

# ---------------------------------------------------------------- Estado
var secas := 0

var lavadora: Array = [null, null]           # cada espacio: null (libre) o {t, listo, nodo, barra}
var tendedero: Array = [null, null, null]    # cada gancho: null (libre) o {t, seca, nodo, barra}
var charcos: Array = []                      # prendas en el agua: {t, estado, nodo, flotador}

var progreso_jalar := 0.0                    # cuánto lleva la E mantenida (0 a HOLD_JALAR)
var progreso_rescate := 0.0                  # cuánto lleva la F mantenida (0 a HOLD_RESCATE)
var _jalar_hecho := false                    # evita recoger otra prenda sin soltar la tecla
var _rescate_hecho := false
var _altura_agua_detectada: float = NAN


func _ready() -> void:
	if get_tree().current_scene != null:
		var nodo_agua := get_tree().current_scene.find_child("Agua", true, false) as Node3D
		if nodo_agua != null:
			_altura_agua_detectada = nodo_agua.global_position.y + 0.06


func _process(delta: float) -> void:
	avanzar(delta)


# ---------------------------------------------------------------- Relojes
## Avanza los relojes: el lavado, el secado y el tiempo del agua. Los tests lo llaman a mano.
func avanzar(delta: float) -> void:
	var dp := delta * velocidad_proceso
	# Lavadora: cada prenda suma tiempo; al llegar a 6 s queda lista (verde y un poco más grande).
	for i in CAPACIDAD_LAVADORA:
		var s = lavadora[i]
		if s == null or s.listo:
			continue
		s.t += dp
		_barra(s, s.t / T_LAVADO)
		if s.t >= T_LAVADO:
			s.listo = true
			s.nodo.scale = Vector3.ONE * 1.25
			_pintar(s.nodo, COLOR_LISTO)
			_quitar_barra(s)
			_mostrar_icono_listo(s)
			prenda_lavada.emit(i)
	# Tendedero: igual, pero a los 15 s la prenda pasa de oscura (mojada) a crema (seca).
	for g in GANCHOS:
		var s = tendedero[g]
		if s == null or s.seca:
			continue
		s.t += dp
		_barra(s, s.t / T_SECADO)
		if s.t >= T_SECADO:
			s.seca = true
			_pintar(s.nodo, COLOR_SECA)
			_quitar_barra(s)
			_mostrar_icono_listo(s)
			prenda_seca.emit(g)
	# Agua: el anillo se mantiene visible los 8 s completos y parpadea en los últimos 2 s.
	for c in charcos.duplicate():
		c.t += delta
		var restante: float = T_RESCATE - c.t
		if is_instance_valid(c.nodo):
			var pulso: float = 1.0 + 0.1 * sin(c.t * 5.5)
			c.nodo.scale = Vector3(pulso, 1.0, pulso)
			if restante <= 2.0:
				c.nodo.visible = int(floor(c.t * 10.0)) % 2 == 0
			else:
				c.nodo.visible = true
			if c.has("flotador") and is_instance_valid(c.flotador):
				(c.flotador as Node3D).position.y = 0.14 + 0.04 * sin(c.t * 4.0)
				(c.flotador as Node3D).rotation.y = c.t * 1.2
		if c.t >= T_RESCATE:
			_quitar_charco(c)
			prenda_perdida.emit(c.estado)


# ---------------------------------------------------------------- Reparto de prendas
## Tiro a la IZQUIERDA con una prenda en `estado`. Devuelve true si la lavadora la aceptó.
## Solo se lava lo que no está seco; si la lavadora está llena (o la prenda ya está seca) cae al agua.
func recibir_en_lavadora(estado: int = SUCIA, slot_objetivo: int = -1) -> bool:
	var libre := -1
	if slot_objetivo >= 0 and slot_objetivo < CAPACIDAD_LAVADORA:
		if lavadora[slot_objetivo] == null:
			libre = slot_objetivo
	else:
		libre = lavadora.find(null)

	if libre == -1 or estado == SECA:
		_al_agua(estado, to_global(_obtener_pos_agua_lavadora(slot_objetivo)))
		return false
	lavadora[libre] = _nueva(libre, pos_lavadora, COLOR_SUCIA, Vector3(0.0, 0.87, -0.36))
	prenda_lavando.emit(libre)
	return true


func _obtener_pos_agua_lavadora(slot_objetivo: int) -> Vector3:
	if slot_objetivo == 1 and pos_lavadora.size() > 1:
		return Vector3(pos_lavadora[1].x + 0.86, pos_agua_lavadora.y, pos_agua_lavadora.z)
	return pos_agua_lavadora


## Tiro a la DERECHA con una prenda en `estado`. Solo se tienden prendas LAVADAS:
## una sucia, una ya seca, o con el tendedero lleno, cae al agua.
func recibir_en_tendedero(estado: int = LAVADA) -> bool:
	var libre := tendedero.find(null)
	if estado != LAVADA or libre == -1:
		_al_agua(estado, to_global(pos_agua_tendedero))
		return false
	tendedero[libre] = _nueva(libre, pos_ganchos, COLOR_MOJADA)
	prenda_tendida.emit(libre)                # el NivelControlador avisa al loro con esto
	return true


## Punto único de entrada cuando un proyectil de prenda cae directo al mar.
func registrar_caida_al_agua(estado: int, posicion_global: Vector3) -> void:
	_al_agua(estado, posicion_global)


# ---------------------------------------------------------------- Recoger prendas (E mantenida)
func hay_para_jalar(sitio: String) -> bool:
	var lista := lavadora if sitio == "lavadora" else tendedero
	for s in lista:
		if s != null and (s.listo if sitio == "lavadora" else s.seca):
			return true
	return false


func jalar(sitio: String, delta: float) -> bool:
	if _jalar_hecho or not hay_para_jalar(sitio):
		progreso_jalar = 0.0
		return false
	progreso_jalar += delta
	if progreso_jalar < HOLD_JALAR:
		return false
	progreso_jalar = 0.0
	_jalar_hecho = true
	if sitio == "lavadora":
		for i in CAPACIDAD_LAVADORA:
			if lavadora[i] != null and lavadora[i].listo:
				_liberar(lavadora, i)
				break
	else:
		for g in GANCHOS:
			if tendedero[g] != null and tendedero[g].seca:
				_liberar(tendedero, g)
				secas += 1
				prenda_retirada.emit(g)
				break
	_avisar_mano()
	return true


func soltar_jalar() -> void:
	progreso_jalar = 0.0
	_jalar_hecho = false


# ---------------------------------------------------------------- Rescate del agua (F mantenida)
func rescatar(delta: float) -> bool:
	if _rescate_hecho or charcos.is_empty():
		progreso_rescate = 0.0
		return false
	progreso_rescate += delta
	if progreso_rescate < HOLD_RESCATE:
		return false
	progreso_rescate = 0.0
	_rescate_hecho = true
	var c = charcos[0]
	_quitar_charco(c)
	prenda_rescatada.emit(c.estado)
	return true


func soltar_rescate() -> void:
	progreso_rescate = 0.0
	_rescate_hecho = false


# ---------------------------------------------------------------- Loro y entrega
func robar(gancho: int) -> bool:
	if gancho < 0 or gancho >= GANCHOS or tendedero[gancho] == null:
		return false
	_liberar(tendedero, gancho)
	prenda_retirada.emit(gancho)
	return true


func entregar(maximo: int) -> int:
	var n := mini(secas, maximo)
	secas -= n
	_avisar_mano()
	return n


func reiniciar() -> void:
	for i in CAPACIDAD_LAVADORA:
		if lavadora[i] != null:
			_liberar(lavadora, i)
	for g in GANCHOS:
		if tendedero[g] != null:
			_liberar(tendedero, g)
	for c in charcos.duplicate():
		_quitar_charco(c)
	secas = 0
	soltar_jalar()
	soltar_rescate()
	_avisar_mano()


func en_lavadora() -> int:
	return CAPACIDAD_LAVADORA - lavadora.count(null)


func en_tendedero() -> int:
	return GANCHOS - tendedero.count(null)


# ---------------------------------------------------------------- Interno: dibujo y limpieza
func _avisar_mano() -> void:
	mano_cambio.emit(secas)


func _nueva(i: int, posiciones: Array[Vector3], color: Color,
		desplazamiento_barra := Vector3(0.0, 0.45, 0.0)) -> Dictionary:
	var m := MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = Vector3(0.5, 0.45, 0.08)
	m.mesh = caja
	m.position = posiciones[i]
	add_child(m)
	_pintar(m, color)
	return {
		"t": 0.0,
		"listo": false,
		"seca": false,
		"nodo": m,
		"barra": null,
		"icono_listo": null,
		"desplazamiento_barra": desplazamiento_barra,
	}


func _liberar(lista: Array, i: int) -> void:
	var s = lista[i]
	if s == null:
		return
	_quitar_barra(s)
	_quitar_icono_listo(s)
	if is_instance_valid(s.nodo):
		s.nodo.queue_free()
	lista[i] = null


func _obtener_altura_superficie() -> float:
	if not is_nan(_altura_agua_detectada):
		return _altura_agua_detectada
	return global_position.y + altura_superficie_agua


## Crea un aro amarillo brillante sobre la superficie del agua con la prenda flotando en el centro.
## Si la prenda cae fuera de lo que se ve (tiro muy fuerte), el charco queda en el borde de la pantalla, del mismo lado
## hacia el que se lanzó, para que el jugador pueda verlo y rescatarlo con la caña en vez de perderlo.
const MARGEN_PANTALLA := Rect2(0.06, 0.20, 0.88, 0.57)     # zona segura de la pantalla (fracción del ancho y del alto), sin el HUD


func _acotar_a_pantalla(pos: Vector3) -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return pos
	var vp := get_viewport().get_visible_rect().size
	var zona := Rect2(vp * MARGEN_PANTALLA.position, vp * MARGEN_PANTALLA.size)
	var pant := cam.unproject_position(pos)
	if zona.has_point(pant) and not cam.is_position_behind(pos):
		return pos                                           # ya está a la vista: no se toca
	var c := Vector2(clampf(pant.x, zona.position.x, zona.end.x), clampf(pant.y, zona.position.y, zona.end.y))
	var golpe: Variant = Plane(Vector3.UP, pos.y).intersects_ray(cam.project_ray_origin(c), cam.project_ray_normal(c))
	return golpe as Vector3 if golpe != null else pos


func _al_agua(estado: int, pos_global: Vector3) -> void:
	var raiz_charco := Node3D.new()
	add_child(raiz_charco)
	var pos_visible := _acotar_a_pantalla(pos_global)
	raiz_charco.global_position = Vector3(pos_visible.x, _obtener_altura_superficie(), pos_visible.z)

	# 1. Aro exterior amarillo brillante (unshaded para que nunca lo oscurezcan sombras)
	var aro := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.80
	aro.mesh = torus
	raiz_charco.add_child(aro)
	_pintar_unshaded(aro, Color(1.0, 0.88, 0.15, 0.96))

	# 2. Relleno interior translúcido
	var disco := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = 0.55
	cyl.height = 0.02
	disco.mesh = cyl
	raiz_charco.add_child(disco)
	_pintar_unshaded(disco, Color(1.0, 0.90, 0.30, 0.30))

	# 3. Prenda flotando encima con el color de su estado (sucia, lavada o seca)
	var flotador := MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = Vector3(0.46, 0.14, 0.42)
	flotador.mesh = caja
	flotador.position = Vector3(0.0, 0.14, 0.0)
	raiz_charco.add_child(flotador)
	_pintar(flotador, _color_por_estado(estado))

	charcos.append({"t": 0.0, "estado": estado, "nodo": raiz_charco, "flotador": flotador})
	prenda_al_agua.emit(estado)


func _color_por_estado(estado: int) -> Color:
	match estado:
		LAVADA:
			return COLOR_LAVADA
		SECA:
			return COLOR_SECA
		_:
			return COLOR_SUCIA


func _quitar_charco(c: Dictionary) -> void:
	if is_instance_valid(c.nodo):
		c.nodo.queue_free()
	charcos.erase(c)


func _barra(s: Dictionary, u: float) -> void:
	if s.barra == null:
		var contenedor := Node3D.new()
		contenedor.name = "BarraProgreso"
		contenedor.position = s.nodo.position + s.desplazamiento_barra
		add_child(contenedor)

		var fondo := MeshInstance3D.new()
		var caja_fondo := BoxMesh.new()
		caja_fondo.size = Vector3(0.9, 0.12, 0.06)
		fondo.mesh = caja_fondo
		_pintar_unshaded(fondo, Color("#172538"))
		contenedor.add_child(fondo)

		var relleno := MeshInstance3D.new()
		var caja_relleno := BoxMesh.new()
		caja_relleno.size = Vector3(0.82, 0.07, 0.08)
		relleno.mesh = caja_relleno
		relleno.position = Vector3(-0.41, 0.0, 0.04)
		_pintar_unshaded(relleno, Color("#F2C94C"))
		contenedor.add_child(relleno)
		s.barra = {"nodo": contenedor, "relleno": relleno}

	var fraccion := clampf(u, 0.02, 1.0)
	var relleno_actual: MeshInstance3D = s.barra.relleno
	relleno_actual.scale.x = fraccion
	relleno_actual.position.x = -0.41 * (1.0 - fraccion)


func _quitar_barra(s: Dictionary) -> void:
	if s.barra != null and is_instance_valid(s.barra.nodo):
		s.barra.nodo.queue_free()
	s.barra = null


func _mostrar_icono_listo(s: Dictionary) -> void:
	var icono := Label3D.new()
	icono.name = "IndicadorRopaLista"
	icono.text = "!"
	icono.font_size = 96
	icono.pixel_size = 0.008
	icono.modulate = Color("#FF9F43")
	icono.outline_size = 14
	icono.outline_modulate = Color("#172538")
	icono.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	icono.no_depth_test = true
	icono.position = s.nodo.position + s.desplazamiento_barra + Vector3(0.0, 0.32, 0.0)
	add_child(icono)
	s.icono_listo = icono
	var tween := create_tween().bind_node(icono).set_loops()
	tween.tween_property(icono, "position:y", icono.position.y + 0.22, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(icono, "position:y", icono.position.y, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func _quitar_icono_listo(s: Dictionary) -> void:
	if s.icono_listo != null and is_instance_valid(s.icono_listo):
		s.icono_listo.queue_free()
	s.icono_listo = null


func _pintar(m: MeshInstance3D, color: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material_override = mat


func _pintar_unshaded(m: MeshInstance3D, color: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material_override = mat
