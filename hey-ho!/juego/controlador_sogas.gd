class_name ControladorSogas
extends Node
## CONTROLADOR DE SOGAS Y LORO para la escena del nivel (borrador_nivel_1.tscn).
##
## El director de ese nivel es GestorNivel1 (Isabella): lleva el reloj, los barcos y el oro. Este nodo NO
## lo reemplaza ni toca su archivo: solo conecta MIS piezas (sogas, loro, sol) con el resto del mapa:
##   - Cada prenda lanzada con la resortera desgasta UNA soga al azar entre las seis.
##   - Cada entrega en el despacho desgasta las sogas del despacho.
##   - R (mantener) repara la soga que el pirata tiene al lado. Reparar ANTES de romperse es gratis (hay 10 s);
##     una soga ya rota cuesta 15 monedas (se descuentan del oro del día) y, si no alcanzan, no se puede reparar.
##   - Si una plataforma se queda sin sus dos sogas, se pierde el nivel.
##   - El loro solo va por ganchos que de verdad tienen una prenda colgada.
##   - Las sogas pasan de un nivel a otro (EstadoJuego.sogas): lo que no se repara sigue igual.
##     Si el nivel se pierde por sogas, se renuevan para que el siguiente intento no empiece perdido.
##
## No hace falta ponerlo en la escena: SistemaSogas lo crea solo cuando encuentra a GestorNivel1.
## (El otro director, NivelControlador de juego/nivel.tscn, ya hace todo esto por su cuenta.)

const TECLA_REPARAR: Key = KEY_R

var sogas: SistemaSogas
var loro: Loro
var estaciones: EstacionesRopa
var gestor: Node                    # GestorNivel1 (Isabella); solo se lee y se le descuenta el oro de reparaciones
var hud: Node

var _municion: Node
var _punto_mano: Node3D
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
	sogas.reparacion_sin_fondos.connect(_on_reparacion_sin_fondos)
	sogas.puede_pagar = func(costo: int) -> bool: return _oro() >= costo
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


## Cada prenda que sale de la munición de Isabella cuenta como un tiro: solo importa que se gastó una prenda.
## (La prenda entra sola a la lavadora/tendedero al chocar; aquí solo se desgasta una soga al azar.)
func _conectar_resortera() -> void:
	if _municion != null and _municion.has_signal("cantidad_prendas_cambiada"):
		_prendas_antes = int(_municion.get("cantidad_prendas"))
		_municion.cantidad_prendas_cambiada.connect(_on_prendas_cambiaron)


func _on_prendas_cambiaron(cantidad: int) -> void:
	var gasto := cantidad < _prendas_antes
	_prendas_antes = cantidad
	if gasto:
		sogas.registrar_lanzamiento()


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


## Oro del día que lleva el gestor (si no hay gestor, no se limita la reparación).
func _oro() -> int:
	return int(gestor.get("_oro_actual")) if gestor != null else 999999


## Quiso reparar una soga rota sin tener las monedas.
func _on_reparacion_sin_fondos(costo: int) -> void:
	_avisar("No tienes monedas para reparar la soga rota (cuesta %d, tienes %d)" % [costo, _oro()], "peligro")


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
	EstadoJuego.reiniciar_sogas()                   # nivel perdido por sogas: se renuevan para volver a intentar
	EstadoJuego.guardar()
	Navegador.ir_a(self, Navegador.RESULTADO)
