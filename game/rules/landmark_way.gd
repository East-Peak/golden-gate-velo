class_name LandmarkWay
extends RefCounted
## The three ways a landmark can be drawn (--landmarks=plain|modeled|generated) and what is shown when the asked
## way has no model: plain, with the reason, so a capture can tell a fallback from the real thing.


static func parse(arg: Variant) -> String:
	return str(arg) if LandmarkSpec.WAYS.has(str(arg)) else Tuning.LANDMARK_WAY_DEFAULT


## {asked, shown, fallback (a model was asked for and plain is shown), unanswered (the reason the file says, or "")}.
static func resolve(spec: LandmarkSpec, asked: String, file_exists: Callable) -> Dictionary:
	var out := {"asked": asked, "shown": "plain", "fallback": false, "unanswered": ""}
	if asked == "plain":
		return out
	var path := spec.way_path(asked)
	if path != "" and file_exists.call(path):
		out.shown = asked
		return out
	out.fallback = true
	out.unanswered = spec.unanswered(asked)
	return out
