class_name ControladorSogas
extends Node
## CONTROLADOR DE SOGAS Y LORO para la escena del nivel (borrador_nivel_1.tscn).
##
## El director de ese nivel es GestorNivel1 (Isabella): lleva el reloj, los barcos y el oro. Este nodo NO
## lo reemplaza ni toca su archivo: solo conecta MIS piezas (sogas, loro, sol) con el resto del mapa:
##   - Cada prenda lanzada con la resortera desgasta la soga de la plataforma donde cae.
##   - Cada entrega en el despacho desgasta las sogas del despacho.
##   - R (mantener) repara la soga que el pirata tiene al lado. Reparar ANTES de romperse es gratis;
##     una soga ya rota cuesta 5 monedas (se descuentan del oro del día).
##   - Si una plataforma se queda sin sus dos sogas, se pierde el nivel.
##   - El loro solo va por ganchos que de verdad tienen una prenda colgada.
##   - Las sogas pasan de un día a otro (EstadoJuego.sogas).
##
## No hace falta ponerlo en la escena: SistemaSogas lo crea solo cuando encuentra a GestorNivel1.
## (El otro director, NivelControlador de juego/nivel.tscn, ya hace todo esto por su cuenta.)

const TECLA_REPARAR: Key = KEY_R
const LIMITE_LADOS := 3.25          # x que separa la lavadora (izquierda) del tendedero (derecha)

var sogas: SistemaSogas
var loro: Loro
var estaciones: EstacionesRopa
var gestor: Node                    # GestorNivel1 (Isabella); solo se lee y se le descuenta el oro de reparaciones
var hud: Node

var _equipo: Node
var _municion: Node
var _punto_mano: Node3D
var _ultima_velocidad := Vector3.ZERO
var _prendas_antes := -1
var _secas_antes := 0
var _r_antes := false
var _guardado := false
var _ultimo_aviso := ""
var _t_aviso := 0.0


## Arranque: busca las piezas en la escena activa y las conecta. Si falta alguna, ese tramo se omite.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var raiz := get_tree().current_scene
	if raiz == null:
		return
	sogas = get_parent() as SistemaSogas
	loro = raiz.find_child("Loro", true, false) as Loro
	estaciones = raiz.find_child("EstacionesRopa", true, false) as EstacionesRopa
	gestor = raiz.find_child("GestorNivel1", true, false)
	hud = raiz.find_child("Hud", true, false)
	_equipo = raiz.find_child("EquipmentManager", true, false)
	_municion = raiz.find_child("MunicionManager", true, false)
	var pirata := raiz.find_child("CharacterBody3D2", true, false)
	if pirata == null:
		pirata = raiz.find_child("PlayerPirata", true, false)
	if pirata != null:
		_punto_mano = pirata.find_child("PuntoMano", true, false) as Node3D
	if sogas == null:
		return

	EstadoJuego.asegurar_carga()
	sogas.modo_prueba = false                       # sin teclas de prueba: solo los controles reales
	_conectar_sol(raiz)
	_conectar_estaciones_y_loro()
	_conectar_resortera()
	sogas.soga_en_peligro.connect(_on_soga_en_peligro)
	sogas.soga_rota.connect(_on_soga_rota)
	sogas.reparacion_cobrada.connect(_on_reparacion_cobrada)
	sogas.nivel_perdido.connect(_on_nivel_perdido)
	sogas.cargar(EstadoJuego.sogas)                 # las sogas vienen del día anterior
	if sogas.sistema_sol:
		sogas.sistema_sol.poner_nivel(EstadoJuego.nivel_actual, false)


## Cada fotograma: lee R y, cuando el gestor termina el nivel, guarda el estado de las sogas.
func _process(delta: float) -> void:
	if sogas == null:
		return
	_leer_reparacion(delta)
	if not _guardado and gestor != null and bool(gestor.get("_nivel_terminado")):
		_guardado = true
		EstadoJuego.sogas = sogas.datos()           # lo que queda de las sogas viaja al taller
		EstadoJuego.guardar()


# ---------------------------------------------------------------- Conexiones
## Las sogas avisan al sol (peligro/derrota) y el sol mueve el cielo del fondo.
func _conectar_sol(raiz: Node) -> void:
	var sol := raiz.find_child("SistemaSol", true, false) as SistemaSol
	if sol == null:
		return
	if sogas.sistema_sol == null:
		sogas.sistema_sol = sol
	var cielo := raiz.find_child("Cielo", true, false) as CieloAtardecer
	if sol.cielo == null and cielo != null:
		sol.cielo = cielo


## El loro solo roba ganchos con prenda colgada; entregar en el despacho desgasta sus sogas.
## (Isabella ya conecta tender/retirar/robar entre EstacionesRopa y el loro: aquí no se repite.)
func _conectar_estaciones_y_loro() -> void:
	if estaciones == null:
		return
	if loro != null:
		loro.modo_prueba = false
		loro.hay_prenda = func(g: int) -> bool:
			return g >= 0 and g < EstacionesRopa.GANCHOS and estaciones.tendedero[g] != null
	_secas_antes = estaciones.secas
	estaciones.mano_cambio.connect(_on_mano_cambio)


## Si las secas en la mano bajaron, se entregó un pedido: desgasta las sogas del despacho (una vez por entrega).
func _on_mano_cambio(secas: int) -> void:
	if secas < _secas_antes:
		sogas.registrar_pedido()
	_secas_antes = secas


## La resortera de Isabella avisa el tiro (disparo_soltado) y la munición descuenta la prenda: solo cuenta
## el tiro si de verdad se gastó una prenda. La prenda entra sola a la lavadora/tendedero al chocar.
func _conectar_resortera() -> void:
	if _equipo != null and _equipo.has_signal("disparo_soltado"):
		_equipo.disparo_soltado.connect(func(velocidad: Vector3, _tipo: int) -> void: _ultima_velocidad = velocidad)
	if _municion != null and _municion.has_signal("cantidad_prendas_cambiada"):
		_prendas_antes = int(_municion.get("cantidad_prendas"))
		_municion.cantidad_prendas_cambiada.connect(_on_prendas_cambiaron)


func _on_prendas_cambiaron(cantidad: int) -> void:
	var gasto := cantidad < _prendas_antes
	_prendas_antes = cantidad
	if gasto:
		_contar_tiro.call_deferred()                # deja que EquipmentManager termine de avisar el tiro


## Calcula dónde cae el tiro y desgasta la soga de esa plataforma (izquierda = lavadora, derecha = tendedero).
func _contar_tiro() -> void:
	var origen := _punto_mano.global_position if _punto_mano else Vector3.ZERO
	var x := x_de_caida(origen, _ultima_velocidad)
	sogas.registrar_lanzamiento("izquierda" if x < LIMITE_LADOS else "derecha", x)


## x donde cae una prenda lanzada desde `origen` con `velocidad` (tiro parabólico, suelo en y = 0).
static func x_de_caida(origen: Vector3, velocidad: Vector3) -> float:
	var g := 9.8
	var t := (velocidad.y + sqrt(velocidad.y * velocidad.y + 2.0 * g * maxf(origen.y, 0.0))) / g
	return origen.x + velocidad.x * t


# ---------------------------------------------------------------- Reparación (R)
## R mantenida: repara la soga que el pirata tiene al lado (a menos de ALCANCE_REPARACION en x).
func _leer_reparacion(delta: float) -> void:
	if get_tree().paused:
		return
	var r := Input.is_key_pressed(TECLA_REPARAR)
	if r:
		var x := _punto_mano.global_position.x if _punto_mano else NAN
		var soga := sogas.soga_cercana(x) if _punto_mano else {}
		if not soga.is_empty():
			sogas.mantener_reparacion(soga["p"], delta, soga["i"])
		else:
			sogas.soltar_reparacion()
			if not _r_antes and _punto_mano:
				if sogas.hay_soga_cerca(x):
					_avisar("Esa soga está en perfecto estado")
				else:
					_avisar("Párate junto a una soga y mantén R para repararla")
	else:
		sogas.soltar_reparacion()
	_r_antes = r


# ---------------------------------------------------------------- Avisos y consecuencias
func _avisar(texto: String, tipo := "info") -> void:
	var ahora := Time.get_ticks_msec() / 1000.0
	if texto == _ultimo_aviso and ahora - _t_aviso < 2.0:
		return
	_ultimo_aviso = texto
	_t_aviso = ahora
	if is_instance_valid(hud) and hud.has_method("mostrar_aviso"):
		hud.mostrar_aviso(texto, tipo)


func _nombre(p: String) -> String:
	return p.capitalize()


func _on_soga_en_peligro(p: String, _i: int) -> void:
	_avisar("¡Soga de %s a punto de romperse! Repárala con R (%d s)" % [_nombre(p), int(SistemaSogas.T_ROTURA)], "peligro")


func _on_soga_rota(p: String, _i: int) -> void:
	_avisar("¡Se rompió una soga de %s! Repararla cuesta %d monedas" % [_nombre(p), SistemaSogas.COSTO_REPARACION], "peligro")


## Reparar una soga YA ROTA cuesta oro: se descuenta del oro del día que lleva el gestor.
func _on_reparacion_cobrada(costo: int) -> void:
	if gestor != null:
		gestor.set("_oro_actual", maxi(0, int(gestor.get("_oro_actual")) - costo))
	_avisar("Reparación: -%d monedas" % costo)


## Una plataforma se quedó sin sus dos sogas: se pierde el nivel. Se cierra el nivel del gestor para que
## no termine dos veces y se manda el resultado marcando "perdido por sogas".
func _on_nivel_perdido() -> void:
	if gestor == null or bool(gestor.get("_nivel_terminado")):
		return
	gestor.set("_nivel_terminado", true)
	_guardado = true
	_avisar("Fin del día: se soltó una plataforma", "peligro")
	await get_tree().create_timer(2.0).timeout      # deja ver el sol apagarse
	EstadoJuego.nivel_actual = 1
	EstadoJuego.terminar_nivel(1, int(gestor.get("_oro_actual")), int(gestor.get("_clientes_atendidos")), GestorNivel1.TOTAL_CLIENTES, true)
	EstadoJuego.sogas = sogas.datos()
	EstadoJuego.guardar()
	Navegador.ir_a(self, Navegador.RESULTADO)
