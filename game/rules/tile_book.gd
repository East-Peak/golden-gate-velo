class_name TileBook
extends RefCounted
## The state of every tile the streamer has asked for: LOADING (a worker is reading it), BUILDING
## (its arrays are back and its nodes are being made a piece at a time), READY (the whole tile, ground,
## roads and colliders together, is in the world) or FAILED (its files could not be read). Each
## request gets a generation number; a result carrying an older generation (the tile was dropped,
## or dropped and asked for again, while a worker was still reading) is refused.

enum State { NONE, LOADING, BUILDING, READY, FAILED }

var _state := {}  # Vector2i -> State
var _gen := {}  # Vector2i -> generation of the live request
var _next_gen := 1


## Starts a load unless one is live; returns the live request's generation.
func request(t: Vector2i) -> int:
	if _state.has(t):
		return _gen[t]
	_state[t] = State.LOADING
	_gen[t] = _next_gen
	_next_gen += 1
	return _gen[t]


## A worker finished reading; false if the result is stale and must be thrown away.
func arrived(t: Vector2i, gen: int, ok: bool) -> bool:
	if not _live(t, gen, State.LOADING):
		return false
	_state[t] = State.BUILDING if ok else State.FAILED
	return true


## Every node of the tile is in the world; false if stale.
func built(t: Vector2i, gen: int) -> bool:
	if not _live(t, gen, State.BUILDING):
		return false
	_state[t] = State.READY
	return true


func unload(t: Vector2i) -> State:
	var was: State = _state.get(t, State.NONE)
	_state.erase(t)
	_gen.erase(t)
	return was


func state(t: Vector2i) -> State:
	return _state.get(t, State.NONE)


func is_ready(t: Vector2i) -> bool:
	return _state.get(t, State.NONE) == State.READY


func generation(t: Vector2i) -> int:
	return _gen.get(t, 0)


func tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(_state.keys())
	return out


func loading_count() -> int:
	return _state.values().count(State.LOADING)


func _live(t: Vector2i, gen: int, expected: State) -> bool:
	return _gen.get(t, -1) == gen and _state.get(t, State.NONE) == expected
