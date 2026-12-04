extends Node

# 汉化增强补丁 · localize.gd v2
# ---------------------------------------------------------------
# 与原版 localize.gd 的差别：
#   1. 除 zh.json 外再加载同目录的 zh_extra.json（本补丁的补充词条）。
#   2. 逐条精确注册之后，为每个词条生成"容错变体"（大小写、首尾空白、
#      结尾标点、省略号写法、连续空格、占位符大小写），一起注册进词条表。
#      原版是"英文原文 = key"的精确匹配，游戏里任何一处多一个句号、
#      少一个空格、全大写/全小写写法不同，整句就落回英文——这是
#      "汉化不全面"最主要的成因。
#   3. 精确词条永远优先，变体只填空位，不会覆盖 zh.json 里的既有翻译。
# ---------------------------------------------------------------

const LOCALE := "zh_CN"
const MAX_VARIANT_LEN := 4000  # 超长文本（整段说明）不做变体，省内存

var _space_re := RegEx.new()
var _pct_re := RegEx.new()


func _enter_tree() -> void:
	var dir: String = get_script().resource_path.get_base_dir()
	var base: Dictionary = _load_dict(dir.path_join("zh.json"))
	if base.is_empty():
		push_error("[Defilade zh-CN] Cannot load zh.json")
		return
	var extra: Dictionary = _load_dict(dir.path_join("zh_extra.json"))
	var combat: Dictionary = _load_dict(dir.path_join("zh_combat.json"))
	var updates: Dictionary = _load_dict(dir.path_join("zh_updates.json"))

	_space_re.compile(" {2,}")
	_pct_re.compile("%[A-Za-z]+")

	var catalog := Translation.new()
	catalog.locale = LOCALE

	# 第一轮：精确词条（后加载的 zh_extra 覆盖 zh.json 的同名 key）
	var exact := {}
	for source in base:
		exact[source] = base[source]
	for source in extra:
		exact[source] = extra[source]
	for source in combat:
		exact[source] = combat[source]
	for source in updates:
		exact[source] = updates[source]
	for source in exact:
		catalog.add_message(source, exact[source])

	# 第二轮：变体（只填空位，不覆盖精确词条）
	var added := 0
	for source in exact:
		var text: String = exact[source]
		if typeof(text) != TYPE_STRING or text.is_empty():
			continue
		for variant in _variants(source):
			if variant.is_empty() or exact.has(variant):
				continue
			if catalog.get_message(variant, LOCALE) != "":
				continue
			catalog.add_message(variant, text)
			added += 1

	TranslationServer.add_translation(catalog)
	TranslationServer.set_locale(LOCALE)
	get_tree().root.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS
	print("[Defilade zh-CN] Loaded ", exact.size(), " messages + ", added, " variants (extra: ", extra.size(), ").")


func _load_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary and not parsed.is_empty():
		return parsed
	push_error("[Defilade zh-CN] Bad JSON: " + path)
	return {}


func _variants(k: String) -> Array:
	var out: Array = []
	if k.length() > MAX_VARIANT_LEN:
		return out
	out.append(k.to_upper())
	out.append(k.to_lower())
	if k.length() > 1:
		out.append(k.substr(0, 1).to_upper() + k.substr(1, k.length() - 1))

	# 首尾空白：词条带尾空格用于拼接（"ENEMY " + name），游戏两边写法常不一致
	var s := k.strip_edges()
	if s != k:
		out.append(s)
		out.append(k + " ")
	else:
		out.append(k + " ")

	# 省略号两种写法
	if k.contains("…"):
		out.append(k.replace("…", "..."))
	if k.contains("..."):
		out.append(k.replace("...", "…"))

	# 结尾标点：多一个句号 / 少一个句号都算命中
	var bare := k.rstrip(".?!:;, ")
	if bare != k:
		out.append(bare)
	else:
		for p in [".", "!", "?", ":"]:
			out.append(k + p)

	# 连续空格压缩
	if k.contains("  "):
		out.append(_space_re.sub(k, " "))

	# 占位符大小写（%D 与 %d 在游戏里写法不一致）
	if k.contains("%"):
		var low := _lower_placeholders(k)
		if low != k:
			out.append(low)
			out.append(low.to_upper())
	return out


func _lower_placeholders(k: String) -> String:
	var out := ""
	var last := 0
	for m in _pct_re.search_all(k):
		out += k.substr(last, m.get_start() - last)
		out += m.get_string().to_lower()
		last = m.get_end()
	out += k.substr(last, k.length() - last)
	return out
