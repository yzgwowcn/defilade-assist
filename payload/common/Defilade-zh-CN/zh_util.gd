class_name ZhUtil
extends RefCounted

const NO_LINE_START := "，。！？、；：）》】」』”’…·,.!?;:)]}%~"
static var _combat_fallback: Font
static var _combat_font_checked := false
static var _combat_fonts := {}


static func t(value: Variant) -> String:
	if value == null:
		return ""
	var s := str(value)
	if s.is_empty():
		return s
	var translated := _translate_text(s)
	if translated != s:
		return translated
	if s.contains("  ·  "):
		var parts := s.split("  ·  ")
		for index in parts.size():
			parts[index] = _translate_text(parts[index])
		return "  ·  ".join(parts)
	return s


static func _translate_text(s: String) -> String:
	var out := String(TranslationServer.translate(s))
	if out != s:
		return out
	var trimmed := s.strip_edges()
	if not trimmed.is_empty() and trimmed != s:
		var tr_trim := String(TranslationServer.translate(trimmed))
		if tr_trim != trimmed:
			var lead := s.find(trimmed)
			var tail_start := lead + trimmed.length()
			return s.substr(0, lead) + tr_trim + s.substr(tail_start)
	if s.begins_with("EARLY ACCESS · "):
		return "抢先体验版 · " + s.substr(15)
	return s


static func combat_font(base: Font) -> Font:
	if base == null:
		return base
	var id := base.get_instance_id()
	if _combat_fonts.has(id):
		return _combat_fonts[id]
	if not _combat_font_checked:
		_combat_font_checked = true
		var windows_dir := OS.get_environment("WINDIR")
		for file in ["msyh.ttc", "simhei.ttf", "simsun.ttc"]:
			var candidate := FontFile.new()
			if not windows_dir.is_empty() and candidate.load_dynamic_font(windows_dir.path_join("Fonts").path_join(file)) == OK:
				_combat_fallback = candidate
				break
	if _combat_fallback == null:
		return base
	var result := base.duplicate() as Font
	var fallbacks := result.fallbacks.duplicate()
	fallbacks.append(_combat_fallback)
	result.fallbacks = fallbacks
	_combat_fonts[id] = result
	return result


static func _is_cjk(code: int) -> bool:
	return (
		(code >= 0x4E00 and code <= 0x9FFF)
		or (code >= 0x3400 and code <= 0x4DBF)
		or (code >= 0x3000 and code <= 0x303F)
		or (code >= 0xFF00 and code <= 0xFFEF)
		or (code >= 0x20000 and code <= 0x2A6DF)
	)


static func _tokenize(s: String) -> Array[Dictionary]:
	var tokens: Array[Dictionary] = []
	var n := s.length()
	var i := 0
	var need_space := false
	while i < n:
		var ch := s[i]
		if ch == " " or ch == "\t":
			need_space = true
			i += 1
			continue
		var code := s.unicode_at(i)
		var tok := ""
		if _is_cjk(code) or NO_LINE_START.find(ch) != -1:
			tok = ch
			i += 1
		else:
			var start := i
			while i < n:
				var c2 := s[i]
				if c2 == " " or c2 == "\t" or _is_cjk(s.unicode_at(i)):
					break
				i += 1
			tok = s.substr(start, i - start)
		# Attach closing/trailing punctuation to the previous token so it never starts a line.
		if not tokens.is_empty() and not need_space and tok.length() == 1 and NO_LINE_START.find(tok) != -1:
			tokens[tokens.size() - 1]["text"] = String(tokens[tokens.size() - 1]["text"]) + tok
		else:
			tokens.append({"text": tok, "space": need_space and not tokens.is_empty()})
		need_space = false
	return tokens


static func _width(f: Font, s: String, px: int) -> float:
	if f == null or s.is_empty():
		return 0.0
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


static func fit(f: Font, s: String, px: int, w: float) -> String:
	var tr_s := t(s)
	if _width(f, tr_s, px) <= w:
		return tr_s
	var cur := tr_s
	while cur.length() > 0 and _width(f, cur + "…", px) > w:
		cur = cur.substr(0, cur.length() - 1)
	return cur.strip_edges() + "…"


static func wrap_lines(f: Font, text: String, px: int, w: float, most: int = 0) -> PackedStringArray:
	var out := PackedStringArray()
	var tr_text := t(text)
	if tr_text.strip_edges().is_empty():
		return out
	for para in tr_text.split("\n"):
		var tokens := _tokenize(para)
		if tokens.is_empty():
			continue
		var line := ""
		for tok in tokens:
			var piece := String(tok["text"])
			var sp := bool(tok["space"])
			var cand := piece if line.is_empty() else (line + (" " if sp else "") + piece)
			if not line.is_empty() and _width(f, cand, px) > w:
				out.append(line)
				line = piece
			else:
				line = cand
		if not line.is_empty():
			out.append(line)
	if most > 0 and out.size() > most:
		var rest := ""
		for k in range(most - 1, out.size()):
			if not rest.is_empty():
				var prev_end := rest.unicode_at(rest.length() - 1)
				var next_start := out[k].unicode_at(0)
				if not _is_cjk(prev_end) and not _is_cjk(next_start):
					rest += " "
			rest += out[k]
		out = out.slice(0, most - 1)
		out.append(fit(f, rest, px, w))
	return out


static func wrap(text: String, f: Font, px: int, w: float, most: int) -> PackedStringArray:
	return wrap_lines(f, text, px, w, most)


static func lines_of(f: Font, s: String, px: int, w: float) -> PackedStringArray:
	return wrap_lines(f, s, px, w, 0)
