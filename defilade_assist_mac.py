#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Defilade 助手 · macOS GUI

Port of the Windows launcher (launcher/PortableLauncher.cs + PortableInstall.cs)
to macOS.  The actual patch is the author's Godot loose-project overlay; this
tool only locates the game, validates the stock PCK, swaps the files and
launches the game.

The tool is GUI-only.  The payload/ directory next to this file is the
author's V3.1 payload.  A few macOS compatibility edits are applied to the
GDScript files while staging; the payload itself is never modified.
"""

import hashlib
import json
import os
import plistlib
import queue
import re
import shutil
import subprocess
import sys
import threading
import time
import traceback
import uuid
from pathlib import Path

try:
    import tkinter as tk
    from tkinter import filedialog, messagebox, font as tkfont
except Exception:  # pragma: no cover - handled by the .command launcher
    sys.stderr.write(
        "需要带 tkinter 的 Python 3。\n"
        "Homebrew 用户可安装 python-tk@3.14，或使用 /usr/bin/python3。\n"
    )
    raise

# --------------------------------------------------------------------------
# Constants
# --------------------------------------------------------------------------

APP_TITLE = "Defilade 助手 · 联机与混战"
TOOL_VERSION = "1.0.0"
STEAM_APP_ID = "5592220"
GAME_BUNDLE = "Defilade.app"
GAME_BINARY = "Contents/MacOS/Defilade"
RESOURCES_DIR = "Contents/Resources"
INFO_PLIST = "Contents/Info.plist"

STOCK_PACK = "Defilade.pck"
ORIGINAL_PACK = "Defilade.original.pck"
PATCH_DIR = "Defilade-zh-CN"
BACKUP_DIR = ".defilade-assist-backup"
STATE_FILE = ".defilade-assist-state.json"
CACHE_DIR = Path.home() / "Library/Caches/DefiladeAssistMac"
LOG_ROOT = Path.home() / "Library/Logs/DefiladeAssistMac"
CONFIG_DIR = Path.home() / "Library/Application Support/DefiladeAssistMac"
CONFIG_FILE = CONFIG_DIR / "config.json"

BASE_DIR = Path(__file__).resolve().parent
PAYLOAD_DIR = BASE_DIR / "payload"

COL_BG = "#12171f"
COL_SURFACE = "#1e2530"
COL_SURFACE_HI = "#26303e"
COL_BORDER = "#2b3543"
COL_FG = "#eff2f6"
COL_SECONDARY = "#b8c2cf"
COL_ACCENT = "#e8c88b"
COL_ACCENT_HOVER = "#f0d8a8"
COL_READY = "#9ce1b7"
COL_ERROR = "#ffb19d"
COL_DISABLED = "#657080"

# Same file list as PortableInstall.cs.
PATCH_FILES = [
    "project.binary",
    "project.godot",
    ".godot/extension_list.cfg",
    ".godot/global_script_class_cache.cfg",
    ".godot/uid_cache.bin",
    "addons/sentry/sentry.gdextension",
    "addons/godotsteam/godotsteam.gdextension",
    "Defilade-zh-CN/bootstrap.gd",
    "Defilade-zh-CN/localize.gd",
    "Defilade-zh-CN/zh_util.gd",
    "Defilade-zh-CN/zh.json",
    "Defilade-zh-CN/zh_extra.json",
    "Defilade-zh-CN/zh_combat.json",
    "Defilade-zh-CN/solo_assist.gd",
    "Defilade-zh-CN/lan_assist.gd",
    "Defilade-zh-CN/lan_cheats.gd",
    "Defilade-zh-CN/lan_battle.gd",
    "Defilade-zh-CN/resources.zip",
    "Defilade-zh-CN/hud_zh.zip",
    "Defilade-zh-CN/skirmish_catalog.json",
]

ZH_READY_MARKERS = [
    "[Defilade zh-CN] Loaded",
    "[Defilade zh-CN] Combat HUD loaded.",
    "[Defilade Assist] Ready.",
]
ZH_ERROR_MARKERS = [
    "[Defilade Assist] Script is missing.",
    "[Defilade Assist] Script could not be loaded.",
    "[Defilade zh-CN] Combat HUD could not load.",
    "[zh-CN] Failed to load the original game resources.",
]
EN_READY_MARKER = "[boot] tester menu up"


# --------------------------------------------------------------------------
# Small helpers
# --------------------------------------------------------------------------

def decode_vdf(value):
    return value.replace("\\\\", "\\").replace('\\"', '"')


def tail_text(path, limit=262144):
    """Return the tail of a UTF-8 log, tolerating a file that is being written."""
    try:
        path = Path(path)
        with path.open("rb") as handle:
            size = path.stat().st_size
            if size > limit:
                handle.seek(-limit, os.SEEK_END)
                handle.readline()
            data = handle.read()
        return data.decode("utf-8", "replace")
    except (OSError, ValueError):
        return ""


def sha256_file(path, progress=None):
    total = max(1, Path(path).stat().st_size)
    digest = hashlib.sha256()
    done = 0
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(8 * 1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
            done += len(chunk)
            if progress is not None:
                progress(done / total)
    return digest.hexdigest().upper()


def run_quiet(args):
    try:
        return subprocess.run(
            args,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        ).returncode
    except OSError:
        return 1


def shorten_path(text, length=64):
    text = str(text)
    if len(text) <= length:
        return text
    keep = max(4, (length - 1) // 2)
    return text[:keep] + "…" + text[-keep:]


def format_bytes(value):
    for unit in ("B", "KiB", "MiB", "GiB"):
        if value < 1024 or unit == "GiB":
            return "%.1f %s" % (value, unit) if unit != "B" else "%d B" % value
        value /= 1024.0
    return str(value)


# --------------------------------------------------------------------------
# Platform / Steam / game discovery
# --------------------------------------------------------------------------

def is_game_app(path):
    try:
        path = Path(path)
        return (
            path.is_dir()
            and (path / INFO_PLIST).is_file()
            and (path / GAME_BINARY).is_file()
            and (path / RESOURCES_DIR).is_dir()
        )
    except OSError:
        return False


def normalize_app_path(raw):
    """Accept a .app, the game folder, or a folder inside the bundle."""
    try:
        path = Path(raw).expanduser().resolve()
    except OSError:
        return None
    for _ in range(6):
        if is_game_app(path):
            return path
        candidate = path / GAME_BUNDLE
        if is_game_app(candidate):
            return candidate
        try:
            for child in sorted(path.glob("*.app")):
                if is_game_app(child):
                    return child
        except OSError:
            pass
        if path.parent == path:
            break
        path = path.parent
    return None


def steam_libraries():
    root = Path.home() / "Library/Application Support/Steam"
    libraries = []
    if root.is_dir():
        libraries.append(root)
    vdf = root / "steamapps/libraryfolders.vdf"
    if vdf.is_file():
        try:
            text = vdf.read_text(encoding="utf-8", errors="replace")
        except OSError:
            text = ""
        for match in re.finditer(r'"path"\s+"((?:\\.|[^"\\])*)"', text):
            candidate = Path(decode_vdf(match.group(1)))
            if candidate.is_absolute() and candidate not in libraries:
                libraries.append(candidate)
    return libraries


def find_game_app():
    for library in steam_libraries():
        apps = library / "steamapps"
        manifest = apps / ("appmanifest_%s.acf" % STEAM_APP_ID)
        install_dir = None
        if manifest.is_file():
            try:
                text = manifest.read_text(encoding="utf-8", errors="replace")
                match = re.search(r'"installdir"\s+"((?:\\.|[^"\\])*)"', text)
                if match:
                    install_dir = decode_vdf(match.group(1))
            except OSError:
                install_dir = None
        candidates = []
        if install_dir:
            candidates.append(apps / "common" / install_dir / GAME_BUNDLE)
        candidates.append(apps / "common" / "Defilade Demo" / GAME_BUNDLE)
        for candidate in candidates:
            if is_game_app(candidate):
                return candidate
    # Last resort: a shallow scan of the default library.
    common = Path.home() / "Library/Application Support/Steam/steamapps/common"
    if common.is_dir():
        try:
            for child in sorted(common.iterdir()):
                candidate = child / GAME_BUNDLE
                if is_game_app(candidate):
                    return candidate
        except OSError:
            pass
    return None


def find_steam_app():
    for candidate in (
        Path("/Applications/Steam.app"),
        Path.home() / "Applications/Steam.app",
    ):
        if candidate.is_dir():
            return candidate
    return None


def steam_running():
    if run_quiet(["pgrep", "-f", "Steam.app/Contents/MacOS/steam_osx"]) == 0:
        return True
    return run_quiet(["pgrep", "-x", "steam_osx"]) == 0


# --------------------------------------------------------------------------
# Builds / payload / macOS script compatibility
# --------------------------------------------------------------------------

class InstallError(RuntimeError):
    pass


class CompatError(InstallError):
    pass


class BuildProfile(object):
    def __init__(self, build_id, size, sha256):
        self.id = build_id
        self.size = size
        self.sha256 = sha256

    def __repr__(self):
        return "BuildProfile(%r, %r)" % (self.id, self.size)


class BuildsManifest(object):
    def __init__(self, path):
        self.profiles = []
        self.error = None
        try:
            text = Path(path).read_text(encoding="utf-8")
            for line in text.splitlines():
                line = line.strip()
                if not line:
                    continue
                fields = line.split("|")
                if (
                    len(fields) != 3
                    or not fields[0].isdigit()
                    or not re.match(r"^[0-9A-Fa-f]{64}$", fields[2])
                ):
                    raise ValueError("builds.txt 格式无效")
                self.profiles.append(
                    BuildProfile(fields[0], int(fields[1]), fields[2].upper())
                )
            if not self.profiles:
                raise ValueError("builds.txt 为空")
            self.profiles.sort(key=lambda item: int(item.id), reverse=True)
        except Exception as exc:
            self.error = str(exc)

    @property
    def latest(self):
        return self.profiles[0] if self.profiles else None

    def by_size(self, size):
        for profile in self.profiles:
            if profile.size == size:
                return profile
        return None

    def by_id(self, build_id):
        for profile in self.profiles:
            if profile.id == build_id:
                return profile
        return None


class Payload(object):
    def __init__(self, root):
        self.root = Path(root)

    def find(self, build_id, relative):
        if build_id:
            override = self.root / build_id / relative
            if override.is_file():
                return override
        common = self.root / "common" / relative
        if common.is_file():
            return common
        raise InstallError("安装包缺少 %s，请检查 payload 是否完整。" % relative)

    def read_bytes(self, build_id, relative):
        return self.find(build_id, relative).read_bytes()


def patch_gd_script(relative, text):
    """Apply the macOS-specific edits to one GDScript file.

    The edits are deterministic and idempotent enough to run on the pristine
    payload on every install.  If the author's script changes shape we raise a
    clear error instead of silently installing a half-patched script.
    """
    if relative == "Defilade-zh-CN/bootstrap.gd":
        text = text.replace(
            "OS.get_executable_path().get_base_dir()",
            'ProjectSettings.globalize_path("res://")',
        )
        # Enable the F8 / LAN / map assistance whenever the patch is active.
        # This means launching from Steam directly works too, with no launch
        # options to edit.
        text = text.replace(
            'OS.get_cmdline_user_args().has("--defilade-assist")', "true"
        )
        text = text.replace('args.has("--defilade-assist")', "true")
        text = re.sub(
            r"\n[ \t]*var args := OS\.get_cmdline_user_args\(\)\n"
            r"[ \t]*if not true:\n[ \t]*return\n",
            "\n",
            text,
        )
        if 'ProjectSettings.globalize_path("res://")' not in text:
            raise CompatError("bootstrap.gd 路径替换失败（作者脚本结构已变化）。")
        if "if true:" not in text:
            raise CompatError("bootstrap.gd 启用修改器失败。")
        if "--defilade-assist" in text:
            raise CompatError("bootstrap.gd 仍包含命令行开关，启用失败。")
    elif relative in (
        "Defilade-zh-CN/solo_assist.gd",
        "Defilade-zh-CN/lan_assist.gd",
    ):
        text = text.replace(
            "OS.get_executable_path().get_base_dir()",
            'ProjectSettings.globalize_path("res://")',
        )
        if "OS.get_executable_path" in text:
            raise CompatError("%s 路径替换失败（作者脚本结构已变化）。" % relative)
    elif relative == "Defilade-zh-CN/zh_util.gd":
        match = re.search(
            r"(?P<indent>[ \t]+)if _combat_fallback == null:\n"
            r"(?P=indent)[ \t]+return base",
            text,
        )
        if match is None:
            raise CompatError("zh_util.gd 字体兜底插入失败（作者脚本结构已变化）。")
        indent = match.group("indent")
        replacement = (
            indent + "if _combat_fallback == null:\n"
            + indent + "\t# macOS: use a system CJK font instead of %WINDIR%.\n"
            + indent + "\tvar system_font := SystemFont.new()\n"
            + indent + '\tsystem_font.font_names = PackedStringArray('
            + '["PingFang SC", "Hiragino Sans GB", "Heiti SC", "Noto Sans CJK SC"])\n'
            + indent + "\t_combat_fallback = system_font\n"
            + indent + "if _combat_fallback == null:\n"
            + indent + "\treturn base"
        )
        text = text[: match.start()] + replacement + text[match.end() :]
        if "SystemFont.new()" not in text:
            raise CompatError("zh_util.gd 字体兜底插入失败。")
    return text


# --------------------------------------------------------------------------
# Session log
# --------------------------------------------------------------------------

class SessionLog(object):
    def __init__(self):
        stamp = time.strftime("%Y%m%d-%H%M%S") + "-" + uuid.uuid4().hex[:8]
        self.dir = LOG_ROOT / stamp
        self.dir.mkdir(parents=True, exist_ok=True)
        self.launcher = self.dir / "launcher.log"
        self.game = self.dir / "game.log"
        self.game_log = self.game
        self.stdout = self.dir / "stdout.log"
        self.write("Defilade 助手 %s · macOS" % TOOL_VERSION)
        self.write("日志目录：%s" % self.dir)

    def write(self, message):
        line = time.strftime("%Y-%m-%d %H:%M:%S") + "  " + str(message) + "\n"
        try:
            with self.launcher.open("a", encoding="utf-8") as handle:
                handle.write(line)
        except OSError:
            pass

    @staticmethod
    def latest():
        try:
            if not LOG_ROOT.is_dir():
                return None
            sessions = sorted([p for p in LOG_ROOT.iterdir() if p.is_dir()])
            for session in reversed(sessions):
                candidate = session / "launcher.log"
                if candidate.is_file():
                    return candidate
        except OSError:
            pass
        return None


# --------------------------------------------------------------------------
# Installer
# --------------------------------------------------------------------------

class GameInstall(object):
    def __init__(self, app_path, payload_dir=None):
        self.app = Path(app_path).resolve()
        self.payload_dir = Path(payload_dir or PAYLOAD_DIR)
        self.manifest = BuildsManifest(self.payload_dir / "builds.txt")
        self.payload = Payload(self.payload_dir)
        self.resources = self.app / RESOURCES_DIR
        self.binary = self.app / GAME_BINARY
        self.stock = self.resources / STOCK_PACK
        self.original = self.resources / ORIGINAL_PACK
        self.state_path = self.resources / STATE_FILE

    # -- basic state -------------------------------------------------------

    def is_valid(self):
        return is_game_app(self.app) and self.resources.is_dir()

    @property
    def app_version(self):
        try:
            with (self.app / INFO_PLIST).open("rb") as handle:
                info = plistlib.load(handle)
            return str(info.get("CFBundleShortVersionString") or "")
        except Exception:
            return ""

    def current_pack(self):
        if self.stock.is_file():
            return self.stock
        if self.original.is_file():
            return self.original
        return None

    def pack_state(self):
        """english / patched / updated / missing."""
        if self.stock.is_file() and self.original.is_file():
            return "updated"
        if self.stock.is_file():
            return "english"
        if self.original.is_file():
            return "patched"
        return "missing"

    def patch_files_present(self):
        return (
            (self.resources / PATCH_DIR / "bootstrap.gd").is_file()
            and (self.resources / ".godot" / "extension_list.cfg").is_file()
            and (self.resources / "project.binary").is_file()
        )

    def size(self):
        pack = self.current_pack()
        try:
            return pack.stat().st_size if pack is not None else 0
        except OSError:
            return 0

    def size_profile(self):
        size = self.size()
        if not size:
            return None
        return self.manifest.by_size(size)

    def game_running(self):
        if not self.binary.exists():
            return False
        return run_quiet(["pgrep", "-f", str(self.binary)]) == 0

    def read_state(self):
        try:
            return json.loads(self.state_path.read_text(encoding="utf-8"))
        except Exception:
            return {}

    def _write_state(self, data):
        try:
            self.state_path.write_text(
                json.dumps(data, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
        except OSError:
            pass

    # -- hash / validation -------------------------------------------------

    def _cache_path(self):
        return CACHE_DIR / "hash-cache.json"

    def _cache_load(self):
        try:
            data = json.loads(self._cache_path().read_text(encoding="utf-8"))
            return data if isinstance(data, dict) else {}
        except Exception:
            return {}

    def _cache_save(self, data):
        try:
            CACHE_DIR.mkdir(parents=True, exist_ok=True)
            self._cache_path().write_text(
                json.dumps(data, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
        except OSError:
            pass

    def verify_pack(self, profile, progress=None):
        """Hash the stock PCK, using a path/size/mtime cache. Returns the hash."""
        pack = self.current_pack()
        if pack is None:
            raise InstallError("找不到游戏资源包。")
        try:
            stat = pack.stat()
        except OSError as exc:
            raise InstallError("无法读取游戏资源包：%s" % exc)
        key = "%s|%d|%d" % (pack, stat.st_size, getattr(stat, "st_mtime_ns", 0))
        cache = self._cache_load()
        cached = cache.get(key)
        if isinstance(cached, dict) and cached.get("sha256"):
            return cached["sha256"]

        last = {"pct": -1}

        def on_hash(pct):
            if progress is None:
                return
            whole = int(pct * 100)
            if whole >= last["pct"] + 2 or whole == 100:
                last["pct"] = whole
                progress(whole)

        digest = sha256_file(pack, on_hash)
        cache[key] = {
            "sha256": digest,
            "profile": profile.id if profile else "",
            "size": stat.st_size,
        }
        # Do not let the cache grow forever.
        if len(cache) > 16:
            cache = dict(list(cache.items())[-16:])
        self._cache_save(cache)
        return digest

    # -- staging -----------------------------------------------------------

    def _stage(self, build_id, staging, session, progress=None):
        prepared = []
        total = len(PATCH_FILES)
        for index, relative in enumerate(PATCH_FILES):
            source = self.payload.find(build_id, relative)
            data = source.read_bytes()
            if relative.endswith(".gd"):
                try:
                    text = data.decode("utf-8")
                except UnicodeDecodeError as exc:
                    raise InstallError("无法解码 %s：%s" % (relative, exc))
                patched = patch_gd_script(relative, text)
                if patched != text:
                    data = patched.encode("utf-8")
                    session.write("macOS 兼容处理：%s" % relative)
            target = staging / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
            prepared.append(relative)
            if progress is not None:
                progress(index + 1, total)
        return prepared

    # -- install -----------------------------------------------------------

    def install(self, session, progress=None, build_id=None):
        if not self.is_valid():
            raise InstallError("所选目录不是有效的 Defilade.app。")
        if self.game_running():
            raise InstallError("请先退出 Defilade Demo，再安装补丁。")
        if self.manifest.error:
            raise InstallError("builds.txt 无法读取：%s" % self.manifest.error)

        pack = self.current_pack()
        if pack is None:
            raise InstallError("找不到 Defilade.pck。请在 Steam 中验证游戏文件完整性。")
        size = self.size()
        if size < 1024 * 1024:
            raise InstallError(
                "游戏资源包不完整（%s）。Steam 可能正在下载或更新，请等更新完成后再试。"
                % format_bytes(size)
            )
        profile = self.manifest.by_size(size)
        unverified = profile is None
        if profile is None:
            profile = self.manifest.latest
            if profile is None:
                raise InstallError("安装包没有可用的版本信息。")
            session.write(
                "未适配构建：大小 %d，使用最新补丁构建 %s 试运行。"
                % (size, profile.id)
            )
        else:
            session.write("检测到构建 %s（%s 字节）。" % (profile.id, format_bytes(size)))

        if progress is not None:
            progress("verify", 0, 100)

        # Verify the stock PCK.  For an unknown size we still hash for the log,
        # but there is nothing to compare it against.
        digest = self.verify_pack(
            profile,
            progress=(
                (lambda pct: progress("verify", int(pct), 100))
                if progress is not None
                else None
            ),
        )
        session.write("PCK SHA-256：%s" % digest)
        if not unverified and digest != profile.sha256:
            raise InstallError(
                "游戏资源校验不一致。Steam 可能正在更新，或文件被修改过。\n"
                "请先在 Steam 中验证游戏文件完整性后再试。"
            )

        if self.game_running():
            raise InstallError("检测到游戏正在运行，已停止安装。")

        staging = self.resources / (".defilade-assist-staging-" + uuid.uuid4().hex[:8])
        backup_root = self.resources / BACKUP_DIR / (
            time.strftime("%Y%m%d-%H%M%S") + "-" + uuid.uuid4().hex[:8]
        )
        applied = []
        archived_original = None
        renamed_stock = False

        try:
            staging.mkdir(parents=True, exist_ok=False)
            session.write("正在暂存补丁文件：%s" % staging)
            if progress is not None:
                progress("stage", 0, len(PATCH_FILES))
            prepared = self._stage(
                profile.id,
                staging,
                session,
                progress=(
                    (lambda done, total: progress("stage", done, total))
                    if progress is not None
                    else None
                ),
            )
            session.write("已准备 %d 个文件。" % len(prepared))

            # Sanity-check the two generated/settings files.  A payload that is
            # missing these would boot without the translation or the assist.
            project_binary = (staging / "project.binary").read_bytes()
            if b"autoload/DefiladeZhCn" not in project_binary:
                raise InstallError("project.binary 缺少 DefiladeZhCn 自动加载项，请检查 payload。")
            class_cache = (staging / ".godot/global_script_class_cache.cfg").read_text(
                encoding="utf-8", errors="replace"
            )
            if "ZhUtil" not in class_cache:
                raise InstallError("global_script_class_cache.cfg 缺少 ZhUtil，请检查 payload。")

            if progress is not None:
                progress("apply", 0, 1)
            for relative in prepared:
                target = self.resources / relative
                staged = staging / relative
                if target.is_file():
                    try:
                        if target.stat().st_size == staged.stat().st_size and target.read_bytes() == staged.read_bytes():
                            staged.unlink()
                            continue
                    except OSError:
                        pass
                    backup = backup_root / relative
                    backup.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(str(target), str(backup))
                    session.write("备份：%s -> %s" % (target.name, backup))
                    applied.append((target, backup))
                else:
                    applied.append((target, None))
                target.parent.mkdir(parents=True, exist_ok=True)
                os.replace(str(staged), str(target))

            # Rename the stock pack last: the original file becomes the backup.
            if self.stock.is_file():
                if self.original.is_file():
                    backup_root.mkdir(parents=True, exist_ok=True)
                    archived_original = backup_root / ORIGINAL_PACK
                    os.replace(str(self.original), str(archived_original))
                    session.write("归档旧的原版资源：%s" % archived_original)
                os.replace(str(self.stock), str(self.original))
                renamed_stock = True
                session.write("已把 Defilade.pck 改名为 Defilade.original.pck。")
            elif self.original.is_file():
                session.write("检测到补丁已处于安装状态（只有 Defilade.original.pck）。")
            else:
                raise InstallError("找不到可用于备份的 Defilade.pck。")

            if progress is not None:
                progress("finish", 1, 1)
            self._write_state(
                {
                    "installed": True,
                    "build": profile.id,
                    "app_version": self.app_version,
                    "tool_version": TOOL_VERSION,
                    "installed_at": time.strftime("%Y-%m-%d %H:%M:%S"),
                    "pack_sha256": digest,
                }
            )
            session.write("补丁安装完成。")
            return profile
        except Exception:
            session.write("安装失败，开始回滚：\n" + traceback.format_exc())
            for target, backup in reversed(applied):
                try:
                    if backup is not None and backup.exists():
                        os.replace(str(backup), str(target))
                    elif target.exists():
                        target.unlink()
                except OSError:
                    pass
            if renamed_stock:
                try:
                    if not self.stock.exists() and self.original.exists():
                        os.replace(str(self.original), str(self.stock))
                except OSError:
                    pass
            if archived_original is not None:
                try:
                    if archived_original.exists() and not self.original.exists():
                        os.replace(str(archived_original), str(self.original))
                except OSError:
                    pass
            raise
        finally:
            try:
                if staging.exists():
                    shutil.rmtree(str(staging), ignore_errors=True)
            except OSError:
                pass

    # -- restore -----------------------------------------------------------

    def restore_english(self, session):
        if not self.is_valid():
            raise InstallError("所选目录不是有效的 Defilade.app。")
        if self.game_running():
            raise InstallError("请先退出 Defilade Demo，再恢复英文。")
        state = self.pack_state()
        if state == "english":
            session.write("当前已经是英文原版。")
        elif state == "updated":
            session.write("Steam 已恢复原版 Defilade.pck；保留旧备份。")
        elif state == "patched":
            os.replace(str(self.original), str(self.stock))
            session.write("已把 Defilade.original.pck 改回 Defilade.pck。")
        else:
            raise InstallError("找不到 Defilade.pck 或 Defilade.original.pck。")
        self._write_state(
            {
                "installed": False,
                "app_version": self.app_version,
                "tool_version": TOOL_VERSION,
                "restored_at": time.strftime("%Y-%m-%d %H:%M:%S"),
            }
        )
        return True

    # -- launch ------------------------------------------------------------

    def ensure_steam(self, status=None):
        if steam_running():
            return
        if status is not None:
            status("正在启动 Steam", "游戏需要 Steam 客户端保持运行。")
        steam = find_steam_app()
        if steam is None:
            raise InstallError("找不到 Steam。请先安装并打开 Steam 客户端。")
        try:
            subprocess.run(["open", "-a", str(steam)], check=False)
        except OSError:
            pass
        for _ in range(60):
            if steam_running():
                return
            time.sleep(1)
        raise InstallError("等待 Steam 启动超时。请手动打开 Steam 后重试。")

    def launch(self, english, session, status=None):
        if self.game_running():
            raise InstallError("Defilade Demo 已经在运行。")
        pack = self.current_pack()
        if pack is None:
            raise InstallError("找不到游戏资源包。")
        if not english and not self.patch_files_present():
            raise InstallError("补丁文件不完整，请重新安装。")
        if english and self.original.is_file() and not self.stock.is_file():
            raise InstallError("当前仍处于补丁状态，请先恢复英文原版。")

        self.ensure_steam(status)

        command = [str(self.binary), "--log-file", str(session.game_log)]
        if not english:
            command.extend(["--", "--defilade-assist"])
        session.write("启动：%s" % " ".join(command))
        if status is not None:
            status("正在启动游戏", "首次启动可能需要 20–60 秒加载资源。")

        session.stdout.parent.mkdir(parents=True, exist_ok=True)
        try:
            with session.stdout.open("ab") as handle:
                process = subprocess.Popen(
                    command,
                    cwd=str(self.app.parent),
                    stdout=handle,
                    stderr=subprocess.STDOUT,
                    start_new_session=True,
                )
        except OSError as exc:
            raise InstallError("无法启动游戏：%s" % exc)
        session.write("游戏进程 PID：%d" % process.pid)

        started = time.time()
        last_status = 0.0
        while True:
            code = process.poll()
            if code is not None:
                return process, False, "游戏进程已退出（退出码 %d）。" % code
            text = tail_text(session.game_log)
            if english:
                if EN_READY_MARKER in text:
                    return process, True, None
            else:
                if all(marker in text for marker in ZH_READY_MARKERS):
                    return process, True, None
                if any(marker in text for marker in ZH_ERROR_MARKERS):
                    return process, False, "游戏已启动，但汉化或修改器加载失败。请查看日志。"
            waited = time.time() - started
            if waited >= 180.0:
                return process, False, "等待游戏加载超时（180 秒）。游戏可能仍在启动，请查看日志。"
            if status is not None and waited - last_status >= 6.0:
                last_status = waited
                status(
                    "正在加载所选版本",
                    "已等待 %d 秒；首次启动和大资源包校验可能需要更久。" % int(waited),
                )
            time.sleep(0.4)


# --------------------------------------------------------------------------
# UI widgets
# --------------------------------------------------------------------------

class FlatButton(tk.Label):
    """A Label that behaves like a flat button (works on Aqua Tk too)."""

    def __init__(
        self,
        master,
        text,
        command=None,
        bg=COL_SURFACE,
        fg=COL_FG,
        hover_bg=COL_SURFACE_HI,
        active_bg=None,
        font=None,
        padx=14,
        pady=8,
        **kwargs
    ):
        kwargs.pop("cursor", None)
        tk.Label.__init__(
            self,
            master,
            text=text,
            bg=bg,
            fg=fg,
            font=font,
            padx=padx,
            pady=pady,
            cursor="hand2",
            **kwargs
        )
        self._command = command
        self._normal_bg = bg
        self._hover_bg = hover_bg
        self._active_bg = active_bg or hover_bg
        self._normal_fg = fg
        self._enabled = True
        self._inside = False
        self._pressed = False
        self.bind("<Enter>", self._on_enter)
        self.bind("<Leave>", self._on_leave)
        self.bind("<Button-1>", self._on_press)
        self.bind("<ButtonRelease-1>", self._on_release)

    def _on_enter(self, _event):
        self._inside = True
        if self._enabled:
            self.configure(bg=self._hover_bg)

    def _on_leave(self, _event):
        self._inside = False
        self._pressed = False
        if self._enabled:
            self.configure(bg=self._normal_bg)

    def _on_press(self, _event):
        if not self._enabled:
            return
        self._pressed = True
        self.configure(bg=self._active_bg)

    def _on_release(self, event):
        if not self._enabled:
            return
        was_pressed = self._pressed
        self._pressed = False
        inside = (
            0 <= event.x < self.winfo_width() and 0 <= event.y < self.winfo_height()
        )
        self.configure(bg=self._hover_bg if inside else self._normal_bg)
        if was_pressed and inside and self._command is not None:
            self._command()

    def set_enabled(self, enabled):
        self._enabled = bool(enabled)
        if self._enabled:
            self.configure(fg=self._normal_fg, cursor="hand2", bg=self._normal_bg)
        else:
            self.configure(fg=COL_DISABLED, cursor="arrow", bg=COL_SURFACE)

    def set_text(self, text):
        self.configure(text=text)


# --------------------------------------------------------------------------
# GUI
# --------------------------------------------------------------------------

class DefiladeAssistApp(object):
    EDITIONS = (("zh", "简体中文和单人修改器"), ("en", "英文原版"))

    def __init__(self, root):
        self.root = root
        self.payload_dir = PAYLOAD_DIR
        self.game = None
        self.edition = "zh"
        self.busy = False
        self.installing = False
        self.starting = False
        self.state = "idle"
        self.process = None
        self.session = None
        self.latest_log = SessionLog.latest()
        self.events = queue.Queue()
        self._closing = False

        root.title(APP_TITLE)
        root.configure(bg=COL_BG)
        root.resizable(False, False)
        root.protocol("WM_DELETE_WINDOW", self.on_close)
        if sys.platform == "darwin":
            try:
                root.tk.call("tk::unsupported::MacWindowStyle", "style", root._w, "plain", "none")
            except Exception:
                pass

        self._build_fonts()
        self._build_ui()
        self._center()

        root.after(60, self._initial_detect)
        root.after(100, self._drain_events)
        root.after(700, self._tick)

    # -- fonts -------------------------------------------------------------

    def _build_fonts(self):
        try:
            families = set(tkfont.families(self.root))
        except Exception:
            families = set()
        family = "PingFang SC"
        for candidate in ("PingFang SC", "Hiragino Sans GB", "Heiti SC", "Helvetica Neue", "Helvetica"):
            if candidate in families:
                family = candidate
                break
        self.font_family = family
        self.f_title = tkfont.Font(family=family, size=21, weight="bold")
        self.font_sub = tkfont.Font(family=family, size=11)
        self.font_label = tkfont.Font(family=family, size=12)
        self.font_value = tkfont.Font(family=family, size=11)
        self.font_status = tkfont.Font(family=family, size=13, weight="bold")
        self.font_detail = tkfont.Font(family=family, size=11)
        self.font_button = tkfont.Font(family=family, size=12)
        self.font_footer = tkfont.Font(family=family, size=10)

    # -- UI ----------------------------------------------------------------

    def _build_ui(self):
        outer = tk.Frame(self.root, bg=COL_BG)
        outer.pack(fill="both", expand=True, padx=26, pady=20)

        tk.Label(
            outer,
            text="Defilade 助手",
            bg=COL_BG,
            fg=COL_FG,
            font=self.f_title,
            anchor="w",
        ).pack(fill="x")
        tk.Label(
            outer,
            text="F8 修改器与局域网联机     F7 单人暂停或继续",
            bg=COL_BG,
            fg=COL_SECONDARY,
            font=self.font_sub,
            anchor="w",
        ).pack(fill="x", pady=(3, 0))

        form = tk.Frame(outer, bg=COL_BG)
        form.pack(fill="x", pady=(18, 0))
        form.grid_columnconfigure(1, weight=1)

        tk.Label(
            form,
            text="游戏目录",
            bg=COL_BG,
            fg=COL_FG,
            font=self.font_label,
            anchor="w",
        ).grid(row=0, column=0, sticky="w", pady=6)

        path_box = tk.Frame(
            form,
            bg=COL_SURFACE,
            highlightbackground=COL_BORDER,
            highlightthickness=1,
            bd=0,
        )
        path_box.grid(row=0, column=1, sticky="ew", padx=10, pady=6)
        self.path_var = tk.StringVar(value="尚未找到游戏目录")
        self.path_label = tk.Label(
            path_box,
            textvariable=self.path_var,
            bg=COL_SURFACE,
            fg=COL_SECONDARY,
            font=self.font_value,
            anchor="w",
            padx=10,
            pady=6,
        )
        self.path_label.pack(fill="both", expand=True)
        self.path_label.bind("<Button-1>", lambda _e: self.open_game_dir())

        self.browse_button = FlatButton(
            form,
            "浏览",
            command=self.browse,
            bg=COL_SURFACE,
            fg=COL_FG,
            hover_bg=COL_SURFACE_HI,
            font=self.font_value,
            padx=18,
            pady=6,
        )
        self.browse_button.grid(row=0, column=2, sticky="e", pady=6)

        tk.Label(
            form,
            text="启动版本",
            bg=COL_BG,
            fg=COL_FG,
            font=self.font_label,
            anchor="w",
        ).grid(row=1, column=0, sticky="w", pady=6)

        self.edition_button = FlatButton(
            form,
            self._edition_text(),
            command=self._show_edition_menu,
            bg=COL_SURFACE,
            fg=COL_FG,
            hover_bg=COL_SURFACE_HI,
            font=self.font_value,
            padx=10,
            pady=8,
            anchor="w",
        )
        self.edition_button.grid(row=1, column=1, columnspan=2, sticky="ew", padx=10, pady=6)

        self.edition_menu = tk.Menu(
            self.root,
            tearoff=0,
            bg=COL_SURFACE,
            fg=COL_FG,
            activebackground=COL_ACCENT,
            activeforeground=COL_BG,
            bd=0,
            relief="flat",
        )
        for key, label in self.EDITIONS:
            self.edition_menu.add_command(
                label=label, command=lambda k=key: self._set_edition(k)
            )

        card = tk.Frame(
            outer,
            bg=COL_SURFACE,
            highlightbackground=COL_BORDER,
            highlightthickness=1,
            bd=0,
        )
        card.pack(fill="x", pady=(18, 0))
        inner = tk.Frame(card, bg=COL_SURFACE)
        inner.pack(fill="both", expand=True, padx=16, pady=12)
        self.status_title = tk.Label(
            inner,
            text="正在查找游戏目录…",
            bg=COL_SURFACE,
            fg=COL_ACCENT,
            font=self.font_status,
            anchor="w",
        )
        self.status_title.pack(fill="x")
        self.status_detail = tk.Label(
            inner,
            text="",
            bg=COL_SURFACE,
            fg=COL_SECONDARY,
            font=self.font_detail,
            anchor="w",
            justify="left",
            wraplength=510,
        )
        self.status_detail.pack(fill="x", pady=(6, 0))

        actions = tk.Frame(outer, bg=COL_BG)
        actions.pack(fill="x", pady=(18, 0))
        self.start_button = FlatButton(
            actions,
            "安装并启动简体中文版",
            command=self.start_clicked,
            bg=COL_ACCENT,
            fg=COL_BG,
            hover_bg=COL_ACCENT_HOVER,
            font=self.font_button,
            padx=18,
            pady=11,
        )
        self.start_button.pack(side="left", fill="x", expand=True)
        self.log_button = FlatButton(
            actions,
            "查看日志",
            command=self.open_log,
            bg=COL_SURFACE,
            fg=COL_FG,
            hover_bg=COL_SURFACE_HI,
            font=self.font_button,
            padx=18,
            pady=11,
        )
        self.log_button.pack(side="left", padx=(10, 0))

        footer = tk.Frame(outer, bg=COL_BG)
        footer.pack(fill="x", pady=(16, 0))
        self.footer_label = tk.Label(
            footer,
            text="",
            bg=COL_BG,
            fg=COL_DISABLED,
            font=self.font_footer,
            anchor="w",
        )
        self.footer_label.pack(side="left", fill="x", expand=True)
        self.folder_link = tk.Label(
            footer,
            text="打开游戏目录",
            bg=COL_BG,
            fg=COL_ACCENT,
            font=self.font_footer,
            cursor="hand2",
        )
        self.folder_link.pack(side="right")
        self.folder_link.bind("<Button-1>", lambda _e: self.open_game_dir())

        self._update_log_button()
        self._set_status("正在查找游戏目录…", "", COL_ACCENT)

    def _center(self):
        self.root.update_idletasks()
        width = max(600, self.root.winfo_reqwidth())
        height = max(470, self.root.winfo_reqheight())
        screen_w = self.root.winfo_screenwidth()
        screen_h = self.root.winfo_screenheight()
        x = max(0, (screen_w - width) // 2)
        y = max(0, (screen_h - height) // 3)
        self.root.geometry("%dx%d+%d+%d" % (width, height, x, y))

    # -- edition -----------------------------------------------------------

    def _edition_text(self):
        for key, label in self.EDITIONS:
            if key == self.edition:
                return label + "   ▾"
        return "启动版本   ▾"

    def _show_edition_menu(self):
        if self.busy:
            return
        self.edition_button.update_idletasks()
        x = self.edition_button.winfo_rootx()
        y = self.edition_button.winfo_rooty() + self.edition_button.winfo_height()
        try:
            self.edition_menu.tk_popup(x, y)
        finally:
            try:
                self.edition_menu.grab_release()
            except Exception:
                pass

    def _set_edition(self, key):
        self.edition = key
        self.edition_button.set_text(self._edition_text())
        if self.state == "failed":
            self.state = "idle"
        if self.state == "idle":
            self.refresh_status()

    # -- status ------------------------------------------------------------

    def _set_status(self, title, detail="", color=COL_ACCENT):
        self.status_title.configure(text=title, fg=color)
        self.status_detail.configure(text=detail or "")

    def _set_busy(self, busy):
        self.busy = bool(busy)
        self.browse_button.set_enabled(not busy)
        self.edition_button.set_enabled(not busy)
        if busy:
            self.start_button.set_enabled(False)
        else:
            self.start_button.set_enabled(self.game is not None and not self._game_running_safe())

    def _game_running_safe(self):
        try:
            return self.game is not None and self.game.game_running()
        except Exception:
            return False

    def _initial_detect(self):
        game = None
        found = find_game_app()
        if found is not None:
            game = GameInstall(found, self.payload_dir)
        else:
            saved = self._load_saved_app()
            if saved is not None:
                game = saved
        self._adopt_game(game)

    def _adopt_game(self, game):
        self.game = game
        if game is None:
            self.path_var.set("尚未找到游戏目录")
            self.state = "idle"
            self._set_status(
                "尚未找到游戏目录",
                "请点「浏览」选择 Steam 中的 Defilade Demo 文件夹（里面包含 Defilade.app）。",
                COL_ERROR,
            )
            self.start_button.set_text("安装并启动简体中文版")
            self.start_button.set_enabled(False)
            self._update_footer()
            return
        self.path_var.set(shorten_path(game.app, 62))
        self.state = "idle"
        self.refresh_status()

    def _load_saved_app(self):
        try:
            data = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
            saved = data.get("app")
            if saved:
                game = normalize_app_path(saved)
                if game is not None:
                    return GameInstall(game, self.payload_dir)
        except Exception:
            pass
        return None

    def _save_app(self, game):
        try:
            CONFIG_DIR.mkdir(parents=True, exist_ok=True)
            CONFIG_FILE.write_text(
                json.dumps({"app": str(game.app)}, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
        except OSError:
            pass

    def refresh_status(self):
        if self.busy or self.starting:
            return
        if self.state in ("ready", "failed"):
            return
        game = self.game
        if game is None or not game.is_valid():
            self._set_status(
                "尚未找到游戏目录",
                "请点「浏览」选择 Steam 中的 Defilade Demo 文件夹（里面包含 Defilade.app）。",
                COL_ERROR,
            )
            self.start_button.set_text("安装并启动简体中文版")
            self.start_button.set_enabled(False)
            self._update_footer()
            return
        if game.game_running():
            self._set_status(
                "Defilade Demo 正在运行",
                "退出当前游戏后，可在这里切换启动版本。",
                COL_ACCENT,
            )
            self.start_button.set_enabled(False)
            self.start_button.set_text(
                "启动英文原版" if self.edition == "en" else "安装并启动简体中文版"
            )
            self._update_footer()
            return

        state = game.pack_state()
        english = self.edition == "en"
        if state == "missing":
            self._set_status(
                "找不到游戏资源包",
                "请在 Steam 中验证 Defilade Demo 的文件完整性。",
                COL_ERROR,
            )
            self.start_button.set_enabled(False)
            self._update_footer()
            return
        if state == "updated":
            self._set_status(
                "检测到 Steam 更新",
                "Steam 已重新下载 Defilade.pck；重新安装补丁即可切换回中文。",
                COL_ACCENT,
            )
            self.start_button.set_text(
                "启动英文原版" if english else "重新安装并启动简体中文版"
            )
            self.start_button.set_enabled(True)
        elif english:
            if state == "patched":
                self._set_status(
                    "可以恢复英文",
                    "启动时会先把 Defilade.original.pck 改回 Defilade.pck。",
                    COL_READY,
                )
                self.start_button.set_text("恢复英文原版并启动")
            else:
                self._set_status(
                    "可以启动",
                    "将以英文原版启动。补丁文件会保留，但不会生效。",
                    COL_READY,
                )
                self.start_button.set_text("启动英文原版")
            self.start_button.set_enabled(True)
        else:
            if state == "patched":
                self._set_status(
                    "汉化和修改器已安装",
                    "可直接启动；主菜单可按 F8 打开修改器 / 局域网联机面板。",
                    COL_READY,
                )
                self.start_button.set_text("启动简体中文版")
            else:
                self._set_status(
                    "可以启动",
                    "将自动把 Defilade.pck 改名并启用简体中文、战斗 HUD 和 F8 修改器。",
                    COL_READY,
                )
                self.start_button.set_text("安装并启动简体中文版")
            self.start_button.set_enabled(True)
        self._update_footer()

    def _update_footer(self):
        game = self.game
        if game is None:
            self.footer_label.configure(text="未找到游戏 · Defilade 助手 %s" % TOOL_VERSION)
            return
        bits = []
        version = game.app_version
        if version:
            bits.append("v" + version)
        profile = game.size_profile()
        if profile is not None:
            bits.append("构建 " + profile.id)
        else:
            size = game.size()
            bits.append("未适配构建" + ((" · %s" % format_bytes(size)) if size else ""))
        state = game.pack_state()
        if state == "patched":
            bits.append("汉化补丁已安装")
        elif state == "updated":
            bits.append("Steam 更新待重装")
        elif state == "english":
            bits.append("英文原版")
        bits.append("工具 " + TOOL_VERSION)
        self.footer_label.configure(text=" · ".join(bits))

    def _update_log_button(self):
        latest = self.latest_log or SessionLog.latest()
        self.latest_log = latest
        self.log_button.set_enabled(bool(latest))

    # -- actions -----------------------------------------------------------

    def browse(self):
        if self.busy:
            return
        initial = None
        if self.game is not None:
            initial = str(self.game.app.parent)
        else:
            common = Path.home() / "Library/Application Support/Steam/steamapps/common"
            if common.is_dir():
                initial = str(common)
        try:
            selected = filedialog.askdirectory(
                parent=self.root,
                title="选择包含 Defilade.app 的文件夹（Defilade Demo）",
                initialdir=initial or str(Path.home()),
                mustexist=True,
            )
        except Exception:
            selected = None
        if not selected:
            return
        game = normalize_app_path(selected)
        if game is None:
            messagebox.showerror(
                "请选择游戏目录",
                "所选的目录里找不到 Defilade.app。\n请选择 Steam 中 Defilade Demo 的安装文件夹。",
                parent=self.root,
            )
            return
        install = GameInstall(game, self.payload_dir)
        self._adopt_game(install)
        self._save_app(install)

    def start_clicked(self):
        if self.busy:
            return
        if self.game is None or not self.game.is_valid():
            self.browse()
            return
        game = self.game
        if game.manifest.error:
            messagebox.showerror(
                "安装包不完整", game.manifest.error, parent=self.root
            )
            return
        if game.game_running():
            self._set_status(
                "Defilade Demo 正在运行",
                "请先完全退出游戏，再启动或安装。",
                COL_ERROR,
            )
            return

        english = self.edition == "en"
        profile = game.size_profile()
        if profile is None and not english:
            if not messagebox.askyesno(
                "版本尚未适配",
                "当前 Steam 版本尚未适配。\n\n"
                "继续将使用补丁包中最新的已验证构建（%s）试运行。\n"
                "如果启动失败，可切换到「英文原版」。\n\n是否继续？"
                % (game.manifest.latest.id if game.manifest.latest else "未知"),
                parent=self.root,
                default="no",
                icon="warning",
            ):
                return

        try:
            session = SessionLog()
        except Exception as exc:
            messagebox.showerror("无法创建日志", str(exc), parent=self.root)
            return

        self.session = session
        self.latest_log = session.launcher
        self._update_log_button()
        self.busy = True
        self.installing = not english
        self.starting = True
        self.state = "starting"
        self.process = None
        self._set_busy(True)
        self._set_status(
            "正在准备所选版本" if english else "正在安装补丁",
            "正在校验游戏资源，请稍候…",
            COL_ACCENT,
        )
        self.start_button.set_text("正在准备…")

        worker = threading.Thread(
            target=self._worker,
            args=(english, session),
            daemon=True,
        )
        worker.start()

    def _worker(self, english, session):
        game = self.game
        try:
            if english:
                self.events.put(
                    ("status", "正在准备英文原版", "正在恢复原版资源包…", COL_ACCENT)
                )
                game.restore_english(session)
            else:
                self.events.put(
                    ("status", "正在安装补丁", "正在校验游戏资源…", COL_ACCENT)
                )

                def progress(phase, done, total):
                    if phase == "verify":
                        text = "正在校验游戏资源（%d%%）…" % done
                    elif phase == "stage":
                        text = "正在复制补丁文件 %d / %d…" % (done, total)
                    elif phase == "apply":
                        text = "正在写入补丁文件…"
                    else:
                        text = "正在完成安装…"
                    self.events.put(("status", "正在安装补丁", text, COL_ACCENT))

                game.install(session, progress=progress)

            self.events.put(
                ("status", "正在启动游戏", "首次启动可能需要 20–60 秒加载资源。", COL_ACCENT)
            )
            process, ready, error = game.launch(
                english,
                session,
                status=lambda title, detail: self.events.put(
                    ("status", title, detail, COL_ACCENT)
                ),
            )
            self.process = process
            if ready:
                self.events.put(("ready", english))
            elif error:
                self.events.put(("not_ready", error))
            while process.poll() is None:
                time.sleep(1)
            self.events.put(("exited", process.returncode, english))
        except Exception as exc:
            session.write("错误：%s\n%s" % (exc, traceback.format_exc()))
            self.events.put(("error", str(exc)))
        finally:
            self.events.put(("worker_done",))

    # -- events ------------------------------------------------------------

    def _drain_events(self):
        try:
            while True:
                event = self.events.get_nowait()
                kind = event[0]
                if kind == "status":
                    self._set_status(event[1], event[2], event[3])
                elif kind == "ready":
                    english = bool(event[1])
                    self.busy = False
                    self.installing = False
                    self.starting = False
                    self.state = "ready"
                    if english:
                        self._set_status(
                            "英文原版已加载",
                            "已从 Steam 启动英文原版。",
                            COL_READY,
                        )
                    else:
                        self._set_status(
                            "汉化和修改器已加载",
                            "主菜单可按 F8 选择自定义遭遇战；关卡内按 F8 打开修改器。",
                            COL_READY,
                        )
                    self.start_button.set_text("游戏运行中…")
                    self.start_button.set_enabled(False)
                    self.browse_button.set_enabled(False)
                    self._update_footer()
                elif kind == "not_ready":
                    self.busy = False
                    self.installing = False
                    self.starting = False
                    self.state = "failed"
                    self._set_status("游戏已启动，但未确认补丁", event[1], COL_ERROR)
                    messagebox.showwarning(
                        "未确认补丁加载",
                        event[1] + "\n\n可点「查看日志」排查。",
                        parent=self.root,
                    )
                    self._set_busy(False)
                    self.start_button.set_text("重试启动")
                    self._update_footer()
                elif kind == "exited":
                    code = event[1]
                    english = bool(event[2]) if len(event) > 2 else False
                    self.busy = False
                    self.installing = False
                    self.starting = False
                    self.process = None
                    if self.state == "ready":
                        if code == 0:
                            self.state = "idle"
                            self._set_status(
                                "游戏已退出",
                                "可以再次启动，或在「启动版本」中切换。",
                                COL_ACCENT,
                            )
                        else:
                            self.state = "failed"
                            self._set_status(
                                "游戏异常退出",
                                "退出码 %s。可点「查看日志」查看末尾输出。" % code,
                                COL_ERROR,
                            )
                    else:
                        self.state = "failed"
                        self._set_status(
                            "游戏在加载完成前退出",
                            "退出码 %s。可点「查看日志」查看原因。" % code,
                            COL_ERROR,
                        )
                    self._set_busy(False)
                    if self.state == "failed":
                        self.start_button.set_text("重试启动")
                    self.refresh_status()
                elif kind == "error":
                    self.busy = False
                    self.installing = False
                    self.starting = False
                    self.state = "failed"
                    self._set_status("无法完成所选操作", str(event[1]), COL_ERROR)
                    messagebox.showerror("Defilade 助手", str(event[1]), parent=self.root)
                    self._set_busy(False)
                    self.start_button.set_text("重试")
                    self.refresh_status()
                elif kind == "worker_done":
                    if not self.starting and self.state not in ("ready",):
                        self.busy = False
                        self.installing = False
                        self._set_busy(False)
                        self.refresh_status()
        except queue.Empty:
            pass
        if not self._closing:
            self.root.after(100, self._drain_events)

    def _tick(self):
        if not self._closing:
            try:
                if not self.busy and not self.starting and self.state == "idle":
                    self.refresh_status()
                self._update_footer()
                self._update_log_button()
            except Exception:
                traceback.print_exc()
            self.root.after(700, self._tick)

    # -- misc actions ------------------------------------------------------

    def open_game_dir(self):
        if self.game is None:
            return
        try:
            subprocess.run(["open", str(self.game.app.parent)], check=False)
        except OSError:
            pass

    def open_log(self):
        path = self.latest_log or SessionLog.latest()
        if path is None or not Path(path).is_file():
            messagebox.showinfo(
                "暂无日志", "还没有启动过游戏，或日志目录不可用。", parent=self.root
            )
            return
        try:
            subprocess.run(["open", str(path)], check=False)
        except OSError:
            messagebox.showinfo("日志位置", str(path), parent=self.root)

    def on_close(self):
        if self.installing:
            messagebox.showwarning(
                "安装正在进行",
                "补丁正在写入，请等安装完成后再关闭。\n"
                "如果卡住，可在活动监视器中强制退出。",
                parent=self.root,
            )
            return
        self._closing = True
        if self.session is not None:
            self.session.write("启动器窗口已关闭。")
        self.root.destroy()


# --------------------------------------------------------------------------
# Entry point
# --------------------------------------------------------------------------

def main():
    try:
        root = tk.Tk()
    except Exception as exc:
        sys.stderr.write("无法创建窗口：%s\n" % exc)
        return 1
    DefiladeAssistApp(root)
    root.mainloop()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        LOG_ROOT.mkdir(parents=True, exist_ok=True)
        crash = LOG_ROOT / "crash.log"
        crash.write_text(
            time.strftime("%Y-%m-%d %H:%M:%S\n") + traceback.format_exc(),
            encoding="utf-8",
        )
        try:
            messagebox.showerror(
                "Defilade 助手",
                "启动器发生错误。\n\n%s\n\n详见：%s" % (traceback.format_exc(limit=1), crash),
            )
        except Exception:
            pass
        raise
