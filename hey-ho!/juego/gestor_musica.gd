extends AudioStreamPlayer
class_name GestorMusica

@export var pista: AudioStream
@export var iniciar_al_entrar := true
@export var repetir := true
@export_range(-40.0, 6.0, 0.1) var nivel_db := -8.0


func _ready() -> void:
	bus = "Musica"
	volume_db = nivel_db
	stream = pista
	if not finished.is_connected(_al_terminar_pista):
		finished.connect(_al_terminar_pista)
	if pista == null:
		push_warning("GestorMusica: asigna una pista en la propiedad 'Pista' del Inspector.")
		return
	if iniciar_al_entrar:
		reproducir()


func configurar_pista(nueva_pista: AudioStream, iniciar: bool = true) -> void:
	detener()
	pista = nueva_pista
	stream = pista
	if iniciar and pista != null:
		reproducir()


func reproducir() -> void:
	if stream == null:
		push_warning("GestorMusica: no hay una pista asignada para reproducir.")
		return
	if not playing:
		play()


func detener() -> void:
	if playing:
		stop()


func _al_terminar_pista() -> void:
	if repetir and stream != null:
		play()
