extends Node

const MAP_DOOR_PATH := "res://scripts/world/map_door.gdc"
const MAP_BUILDS := {
    "3c6ebbaccd3504e9a3c3473573b48a16": ["20d6ec38add9e730b03f04551f62b90f", 96],
    "9358aa81cdb1903e82d2a0718bc0599a": ["b1060701804749037483fc9223612800", 99],
}

var startup_audio: Array[Resource] = []

func _init() -> void:
    var game_dir := OS.get_executable_path().get_base_dir()
    var original := game_dir.path_join("Defilade.original.pck")
    if not ProjectSettings.load_resource_pack(original, false):
        push_error("[zh-CN] Failed to load the original game resources.")
        return
    if OS.get_cmdline_user_args().has("--defilade-assist"):
        _mount_map_assist()
    var overlay := game_dir.path_join("Defilade-zh-CN/resources.zip")
    if FileAccess.file_exists(overlay) and not ProjectSettings.load_resource_pack(overlay, true):
        push_error("[zh-CN] Failed to load localized game resources.")
    var combat_hud := game_dir.path_join("Defilade-zh-CN/hud_zh.zip")
    if FileAccess.file_exists(combat_hud) and ProjectSettings.load_resource_pack(combat_hud, true):
        print("[Defilade zh-CN] Combat HUD loaded.")
    else:
        push_warning("[Defilade zh-CN] Combat HUD could not load.")
    # MenuMusic starts inside the main scene's _ready(). Keeping the sounds
    # cached avoids pumping deferred UI calls while the scene is entering.
    for path in ["res://Assets/Audio/music/defilade_soundtrack.ogg",
                 "res://Assets/Audio/music/menu_theme.ogg",
                 "res://Assets/Audio/ambience/wind_0.ogg",
                 "res://Assets/Audio/ambience/wind_1.ogg"]:
        var stream := ResourceLoader.load(path, "AudioStream")
        if stream:
            startup_audio.append(stream)


func _mount_map_assist() -> void:
    var door_hash := FileAccess.get_md5(MAP_DOOR_PATH)
    var build: Array = MAP_BUILDS.get(door_hash, [])
    if build.is_empty() or FileAccess.get_md5("res://scripts/world/map_gen.gdc") != build[0]:
        return
    var path := "user://defilade-map-assist-v3-%s.zip" % door_hash
    if not FileAccess.file_exists(path):
        var patch := _patch_map_door(build[1])
        if patch.is_empty():
            return
        var temporary := "%s.%d.tmp" % [path, OS.get_process_id()]
        var zip := ZIPPacker.new()
        if zip.open(temporary) != OK:
            return
        var complete := false
        if zip.start_file(MAP_DOOR_PATH.trim_prefix("res://")) == OK:
            var written := zip.write_file(patch)
            complete = zip.close_file() == OK and written == OK
        if zip.close() == OK and complete:
            DirAccess.rename_absolute(temporary, path)
        if FileAccess.file_exists(temporary):
            DirAccess.remove_absolute(temporary)
    if FileAccess.file_exists(path) and ProjectSettings.load_resource_pack(ProjectSettings.globalize_path(path), true):
        Engine.set_meta(&"defilade_assist_map_route", true)


func _patch_map_door(expression_line: int) -> PackedByteArray:
    # This build-pinned token buffer adds an optional local preview selector
    # before the map door's original active-settings expression.
    var file := FileAccess.get_file_as_bytes(MAP_DOOR_PATH)
    var source := file.slice(12).decompress(file.decode_u32(8), FileAccess.COMPRESSION_ZSTD)
    var id_count := source.decode_u32(0)
    var constant_count := source.decode_u32(4)
    var line_count := source.decode_u32(8)
    var token_count := source.decode_u32(12)
    var ids: Array[String] = []
    var offset := 16
    for index in id_count:
        var length := source.decode_u32(offset)
        offset += 4
        var name := ""
        for character in length:
            name += String.chr(source.decode_u32(offset) ^ 0xb6b6b6b6)
            offset += 4
        ids.append(name)
    var constant_offset := offset
    for index in constant_count:
        var length := source.decode_var_size(offset)
        if length <= 0:
            return PackedByteArray()
        offset += length
    var positions := source.slice(offset, offset + line_count * 16)
    offset += positions.size()
    var row_id := ids.find("rows")
    var insertion := -1
    for index in token_count:
        var wide := (source[offset] & 128) != 0
        var token := source.decode_u32(offset) if wide else source[offset]
        if token == ((row_id << 8) | 130) and source.decode_u32(offset + 4) == expression_line:
            insertion = index
            break
        offset += 8 if wide else 5
    if insertion < 0:
        return PackedByteArray()

    var names := PackedByteArray()
    var tokens := PackedByteArray()
    var words := ["Engine", ".", "get_meta", "(", "#key", ")", ".", "call", "(",
        "cfg", ",", "who", ",", "exact", ",", "rows", ")", "if",
        "Engine", ".", "has_meta", "(", "#key", ")", "else"]
    var punctuation := {".": 81, "(": 77, ")": 78, ",": 79, "if": 40, "else": 42}
    for word: String in words:
        var token := 0
        if word == "#key":
            token = (constant_count << 8) | 3
        elif punctuation.has(word):
            token = int(punctuation[word])
        else:
            var index := ids.find(word)
            if index < 0:
                index = ids.size()
                ids.append(word)
                names = _append_u32(names, word.length())
                for character in word.length():
                    names = _append_u32(names, word.unicode_at(character) ^ 0xb6b6b6b6)
            token = (index << 8) | 2
        tokens = _append_u32(tokens, token | 128)
        tokens = _append_u32(tokens, expression_line)
    for position in range(0, positions.size(), 8):
        var index := positions.decode_u32(position)
        if index >= insertion:
            positions.encode_u32(position, index + words.size())

    var first_token := constant_offset
    for index in constant_count:
        first_token += source.decode_var_size(first_token)
    var body := source.slice(0, constant_offset) + names + source.slice(constant_offset, first_token)
    body.append_array(var_to_bytes("defilade_assist_map_selector"))
    body.append_array(positions)
    body.append_array(source.slice(first_token + positions.size(), offset))
    body.append_array(tokens)
    body.append_array(source.slice(offset))
    body.encode_u32(0, ids.size())
    body.encode_u32(4, constant_count + 1)
    body.encode_u32(12, token_count + words.size())
    var header := file.slice(0, 12)
    header.encode_u32(8, body.size())
    return header + body.compress(FileAccess.COMPRESSION_ZSTD)


func _append_u32(buffer: PackedByteArray, value: int) -> PackedByteArray:
    var offset := buffer.size()
    buffer.resize(offset + 4)
    buffer.encode_u32(offset, value)
    return buffer



func _enter_tree() -> void:
    var translation_script := load("res://Defilade-zh-CN/localize.gd") as GDScript
    if translation_script and translation_script.can_instantiate():
        var translator := translation_script.new() as Node
        if translator:
            add_child(translator)

func _ready() -> void:
    get_tree().process_frame.connect(_release_startup_audio, CONNECT_ONE_SHOT)
    _restore_locale_after_game_ready.call_deferred()
    _load_defilade_solo_assist.call_deferred()

func _release_startup_audio() -> void:
    startup_audio.clear()


func _restore_locale_after_game_ready() -> void:
    var tree := get_tree()
    var scene := tree.current_scene
    while not is_instance_valid(scene) or not scene.is_node_ready():
        await tree.process_frame
        scene = tree.current_scene
    TranslationServer.set_locale("zh_CN")
    tree.root.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS



# Defilade solo assist loader
func _load_defilade_solo_assist() -> void:
    var args := OS.get_cmdline_user_args()
    if not args.has("--defilade-assist"):
        return
    var path := OS.get_executable_path().get_base_dir().path_join("Defilade-zh-CN/solo_assist.gd")
    if not FileAccess.file_exists(path):
        push_warning("[Defilade Assist] Script is missing.")
        return
    var script := GDScript.new()
    script.source_code = FileAccess.get_file_as_string(path)
    if script.reload() != OK or not script.can_instantiate():
        push_error("[Defilade Assist] Script could not be loaded.")
        return
    add_child(script.new() as Node)
