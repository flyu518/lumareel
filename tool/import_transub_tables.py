#!/usr/bin/env python3
"""Import readable Transub Player tables into Lumareel v2 private profiles.

This tool is intentionally read-only with respect to Transub Player:

* It reads only known readable JSON tables under ``Assets/`` / ``data/`` (or
  explicit file overrides) and, when the user passes ``--user-glossary``, that
  one explicitly named file.
* It never reads ``domain-pack.seal``, ``data/settings.json`` (including
  ``glossaryPath``), logs, caches, previews or models.
* It refuses to use the Transub installation directory as an output directory.
* Generated files contain private terminology. They are written only to the
  explicitly supplied ``--out-dir`` (or not at all with ``--dry-run``); the
  script never writes into its own repository.

The Lumareel profile format is documented in
``lib/services/subtitle_profile_store.dart``. Python regex compilation here is
only a conservative pre-check; ``--dart-check`` can additionally ask a local
Dart SDK to compile each generated literal rule with Dart's RegExp engine.
Lumareel's own loader remains the final authority when the profiles are loaded.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Any, NoReturn, Sequence


TARGET_LANGS = ("zh-Hans", "zh-Hant", "en", "ja")
DEFAULT_TARGET_LANG = "zh-Hans"
DEFAULT_ID_PREFIX = "private.transub"
DEFAULT_PRIORITY = 60

ID_PATTERN = re.compile(r"^[A-Za-z0-9._-]+$")
_DOLLAR_REFERENCE_PATTERN = re.compile(r"\$\{([0-9]+)\}|\$([0-9]+)")
_DART_REGEX_META = frozenset("^$\\.*+?()[]{}|")

PACK_ID_SUFFIXES = {
    "asr-fixes-ja": ".asr-fixes-ja",
    "names-ja-zh": ".names-ja-zh",
    "user-glossary": ".user-glossary",
}

# Only the explicitly known readable tables are searched. Deliberately no
# globbing of arbitrary JSON: data/glossary.json or other user files could be
# private and must not be auto-discovered.
ASR_TABLE_LOCATIONS = (
    "Assets/ja-asr-general-fixes.json",
    "data/ja-asr-general-fixes.json",
)
NAMES_TABLE_LOCATIONS = (
    "Assets/ja-name-zh-fixes.json",
    "data/ja-name-zh-fixes.json",
)

_TOP_LEVEL_KEYS = {
    "version",
    "id",
    "name",
    "description",
    "match",
    "stages",
}
_STAGE_FIELDS = {
    "recognize": {
        "stripPatterns",
        "dropPatterns",
        "noisePhrases",
        "sourceReplacements",
        "userPrompt",
    },
    "translate": {"promptSuffix", "glossary"},
    "postTranslate": {"translationReplacements", "userPrompt"},
}

SKIP_LABELS = {
    "invalid_entry": "非对象条目",
    "invalid_types": "字段类型异常",
    "empty_source": "空源词",
    "empty_target": "空目标",
    "noop": "原文与目标相同",
    "duplicate_source": "重复源词",
    "unsupported_replacement": "替换文本含 $0 反向引用",
    "invalid_source": "source 字段异常",
    "invalid_target": "target 字段异常",
    "invalid_aliases": "aliases 字段异常",
    "duplicate": "重复条目",
    "source_conflict": "源词冲突",
    "alias_conflict": "别名冲突",
    "invalid_enabled": "enabled 类型异常",
    "enabled_false": "enabled=false",
    "invalid_canonical": "canonical 字段异常",
    "empty_canonical": "空 canonical",
    "invalid_case_sensitive": "caseSensitive 类型异常",
    "empty_aliases": "空 aliases",
    "no_usable_alias": "无可用别名",
    "no_usable_rule": "无可生成规则",
    "alias_noop": "别名等于 canonical",
    "alias_duplicate": "重复别名规则",
    "alias_rule_conflict": "别名映射冲突",
    "canonical_overlap": "别名会命中 canonical 文本",
}

ASR_DESCRIPTION = (
    "来源：Transub Player 安装目录中的可读通用日语 ASR 修正表"
    "（ja-asr-general-fixes.json 等价表），属于通用规则而非密封领域包。"
    "转换时把 from 作为字面量做正则转义、to 原样写入 "
    "recognize.sourceReplacements，并保留原表顺序；仅作用于新生成字幕的识别原文。"
    "match.filenameKeywords 为空，默认不参与自动匹配，请在「管理优化配置」中手动启用。"
)
NAMES_DESCRIPTION = (
    "来源：Transub Player 安装目录中的可读日语→中文名称修正表"
    "（ja-name-zh-fixes.json 等价表）。映射为 translate.glossary：source 为 ja 写法，"
    "target 为 zh（简体中文），aliases 为常见误译；仅当目标语言为简体中文"
    "（--target-lang zh-Hans）时生成。源表只有 zh 字段且未做简繁转换，因此不用于 "
    "zh-Hant。match.filenameKeywords 为空，默认不参与自动匹配，请在「管理优化配置」中手动启用。"
)
USER_DESCRIPTION = (
    "来源：用户通过 --user-glossary 显式提供的 Transub 用户术语表"
    "（可能含私人内容，请勿提交到公开仓库）。仅导入 enabled 非 false 的条目，"
    "将 aliases 按字面量正则转义后写入 postTranslate.translationReplacements，"
    "替换为 canonical，实现全局译后规范化；caseSensitive 逐条映射。"
    "该表没有目标语言元数据，启用前请确认 canonical/aliases 与当前译文语言一致；"
    "match.filenameKeywords 为空，默认不参与自动匹配。"
)


class ToolError(Exception):
    """A user-facing error; messages never include table entry contents."""


@dataclass(frozen=True)
class RuleCheck:
    pattern: str
    source: str
    case_sensitive: bool


@dataclass
class PackResult:
    key: str
    pack_id: str = ""
    source_path: Path | None = None
    total: int = 0
    converted: int = 0
    rules: int = 0
    source_terms: int = 0
    aliases: int = 0
    skipped: Counter[str] = field(default_factory=Counter)
    rule_skips: Counter[str] = field(default_factory=Counter)
    profile: dict[str, Any] | None = None
    json_text: str | None = None
    checks: list[RuleCheck] = field(default_factory=list)
    skip_reason: str | None = None
    not_applicable: bool = False
    notes: list[str] = field(default_factory=list)


@dataclass
class PlannedWrite:
    result: PackResult
    target: Path
    target_exists: bool
    make_backup: bool
    backup_path: Path | None = None


@dataclass
class DartCheckOutcome:
    status: str = "not_requested"  # not_requested | unavailable | passed
    checked: int = 0
    detail: str = ""


@dataclass
class _UserEntry:
    index: int
    canonical: str
    aliases: list[str]
    case_sensitive: bool


@dataclass
class _UserRule:
    order: int
    entry_index: int
    alias: str
    canonical: str
    case_sensitive: bool


def _configure_stdio() -> None:
    """Emit UTF-8 so redirected output and modern terminals are deterministic."""
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except (AttributeError, OSError, ValueError):
            pass


def _default_transub_root() -> Path | None:
    local = os.environ.get("LOCALAPPDATA", "").strip()
    if not local:
        return None
    return Path(local) / "Programs" / "Transub Player"


def _expand_cli_path(raw: str) -> Path:
    return Path(os.path.expandvars(raw)).expanduser().resolve()


def _is_within(child: Path, parent: Path) -> bool:
    try:
        child_text = os.path.normcase(str(child.resolve()))
        parent_text = os.path.normcase(str(parent.resolve()))
        return os.path.commonpath([child_text, parent_text]) == parent_text
    except ValueError:
        return False


def _normalize_target_lang(value: str) -> str:
    key = value.strip().lower().replace("_", "-")
    return {
        "zh-hans": "zh-Hans",
        "zh-hant": "zh-Hant",
        "en": "en",
        "ja": "ja",
    }.get(key, value)


def _type_name(value: Any) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "boolean"
    if isinstance(value, dict):
        return "object"
    if isinstance(value, list):
        return "array"
    if isinstance(value, str):
        return "string"
    if isinstance(value, (int, float)):
        return "number"
    return type(value).__name__


def _is_trim_whitespace(ch: str) -> bool:
    # Dart String.trim() removes Unicode White_Space plus U+FEFF. Python's
    # isspace() is a close superset for our conservative edge escaping.
    return ch.isspace() or ch == "\ufeff"


def escape_dart_regex_literal(text: str) -> str:
    """Escape *text* so Dart's RegExp matches it literally.

    Only ECMAScript regex metacharacters (and control / line-terminator /
    edge-whitespace characters) are escaped. In particular we do not blindly
    reuse Python's re.escape output: Python may emit escapes such as ``\\-`` or
    a backslash followed by a literal newline, which are unnecessary or unsafe
    for Dart RegExp. Leading/trailing whitespace is emitted as ``\\uXXXX`` so
    it survives Lumareel's ``pattern.trim()`` parser. The result always has zero
    capturing groups and is also accepted by Python's re.compile for
    generated literals.
    """
    length = len(text)
    left = 0
    while left < length and _is_trim_whitespace(text[left]):
        left += 1
    right = length
    while right > left and _is_trim_whitespace(text[right - 1]):
        right -= 1

    out: list[str] = []
    for index, ch in enumerate(text):
        code = ord(ch)
        at_trim_edge = (index < left or index >= right) and _is_trim_whitespace(ch)
        if at_trim_edge and code <= 0xFFFF:
            out.append(f"\\u{code:04x}")
        elif code < 0x20 or code == 0x7F:
            out.append(f"\\x{code:02x}")
        elif ch in ("\u2028", "\u2029"):
            out.append(f"\\u{code:04x}")
        elif ch in _DART_REGEX_META:
            out.append("\\" + ch)
        else:
            out.append(ch)
    return "".join(out)


def _has_zero_backref(replacement: str) -> bool:
    """True when Lumareel would treat a $ token as its whole match.

    Lumareel's ``_replaceWithBackreferences`` expands ``$n`` / ``${n}`` tokens.
    Generated patterns have zero capture groups, so only a zero-valued index
    resolves (to group 0, i.e. the matched text) and would silently discard a
    literal ``$0``. Such entries are skipped instead of modified.
    """
    for match in _DOLLAR_REFERENCE_PATTERN.finditer(replacement):
        digits = match.group(1) or match.group(2) or ""
        if digits and all(ch == "0" for ch in digits):
            return True
    return False


def _make_literal_rule(
    source: str,
    replacement: str,
    case_sensitive: bool,
    field_name: str,
) -> tuple[dict[str, Any], RuleCheck]:
    pattern = escape_dart_regex_literal(source)
    if not pattern or pattern != pattern.strip():
        raise ToolError(f"内部错误：{field_name} 生成的 pattern 为空或含首尾空白。")
    try:
        compiled = re.compile(pattern)
    except re.error as exc:
        raise ToolError(
            f"内部错误：{field_name} 生成的 pattern 无法由 Python re.compile 预检。"
        ) from exc
    if compiled.groups != 0 or compiled.fullmatch(source) is None:
        raise ToolError(
            f"内部错误：{field_name} 生成的 pattern 未通过字面量/零捕获组自检。"
        )
    rule = {
        "pattern": pattern,
        "replacement": replacement,
        "caseSensitive": bool(case_sensitive),
    }
    return rule, RuleCheck(pattern, source, bool(case_sensitive))


def _read_json_file(path: Path) -> Any:
    try:
        raw = path.read_bytes()
    except OSError as exc:
        raise ToolError(f"无法读取 {path}（{exc.strerror or 'I/O 错误'}）。") from exc
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        raise ToolError(f"{path} 不是有效的 UTF-8 JSON（字节偏移 {exc.start}）。") from exc
    try:
        return json.loads(text)
    except json.JSONDecodeError as exc:
        raise ToolError(
            f"{path} 的 JSON 解析失败（第 {exc.lineno} 行第 {exc.colno} 列）。"
        ) from exc


def _dedupe_trimmed(values: Sequence[str]) -> list[str]:
    seen: set[str] = set()
    result: list[str] = []
    for value in values:
        cleaned = value.strip()
        if not cleaned or cleaned in seen:
            continue
        seen.add(cleaned)
        result.append(cleaned)
    return result


def _format_counts(counts: Counter[str]) -> str:
    if not counts:
        return "无"
    known = [key for key in SKIP_LABELS if counts.get(key)]
    extra = sorted(key for key in counts if key not in SKIP_LABELS and counts[key])
    parts = [
        f"{SKIP_LABELS.get(key, key)} {counts[key]}" for key in [*known, *extra]
    ]
    return "、".join(parts)


def _validate_id_prefix(prefix: str) -> None:
    if not prefix or not ID_PATTERN.fullmatch(prefix):
        raise ToolError(
            "--id-prefix 非法：只能包含 ASCII 字母、数字、点、下划线和连字符，且不能为空。"
        )
    if prefix.startswith("builtin.") or prefix == "builtin":
        raise ToolError("--id-prefix 不能使用保留前缀 builtin.。")


def _validate_profile_id(value: str, what: str = "id") -> None:
    if not value or not ID_PATTERN.fullmatch(value):
        raise ToolError(
            f"{what} 非法：只能包含 ASCII 字母、数字、点、下划线和连字符，且不能为空。"
        )
    if value.startswith("builtin."):
        raise ToolError(f"{what} 不能以保留前缀 builtin. 开头。")


def _pack_ids(prefix: str) -> dict[str, str]:
    ids = {key: f"{prefix}{suffix}" for key, suffix in PACK_ID_SUFFIXES.items()}
    for key, value in ids.items():
        _validate_profile_id(value, f"{key} 的 id")
    return ids


def _make_profile(
    pack_id: str,
    name: str,
    description: str,
    stages: dict[str, Any],
) -> dict[str, Any]:
    return {
        "version": 2,
        "id": pack_id,
        "name": name,
        "description": description,
        "match": {"filenameKeywords": [], "priority": DEFAULT_PRIORITY},
        "stages": stages,
    }


def _validation_error(pack_id: str, detail: str) -> NoReturn:
    raise ToolError(f"生成配置校验失败（{pack_id}）：{detail}。")


def _validate_nonempty_string_list(
    value: Any,
    pack_id: str,
    field_name: str,
) -> None:
    if not isinstance(value, list):
        _validation_error(pack_id, f"{field_name} 必须是数组")
    for index, item in enumerate(value):
        if type(item) is not str or not item or item != item.strip():
            _validation_error(
                pack_id, f"{field_name}[{index}] 必须是非空、无首尾空白的字符串"
            )


def _validate_replacements(value: Any, pack_id: str, field_name: str) -> None:
    if not isinstance(value, list):
        _validation_error(pack_id, f"{field_name} 必须是对象数组")
    for index, item in enumerate(value):
        location = f"{field_name}[{index}]"
        if not isinstance(item, dict) or set(item) != {
            "pattern",
            "replacement",
            "caseSensitive",
        }:
            _validation_error(
                pack_id,
                f"{location} 必须且只能包含 pattern、replacement、caseSensitive",
            )
        pattern = item["pattern"]
        replacement = item["replacement"]
        case_sensitive = item["caseSensitive"]
        if type(pattern) is not str or not pattern or pattern != pattern.strip():
            _validation_error(
                pack_id, f"{location}.pattern 必须是非空、无首尾空白的字符串"
            )
        if type(replacement) is not str:
            _validation_error(pack_id, f"{location}.replacement 必须是字符串")
        if type(case_sensitive) is not bool:
            _validation_error(pack_id, f"{location}.caseSensitive 必须是布尔值")
        try:
            compiled = re.compile(pattern)
        except re.error as exc:
            raise ToolError(
                f"生成配置校验失败（{pack_id}）：{location}.pattern 无法由 Python "
                "re.compile 预检。"
            ) from exc
        if compiled.groups != 0:
            _validation_error(pack_id, f"{location}.pattern 必须无捕获组")
        if _has_zero_backref(replacement):
            _validation_error(
                pack_id, f"{location}.replacement 含会被解释为整段匹配的 $0 写法"
            )


def _validate_glossary(value: Any, pack_id: str, field_name: str) -> None:
    if not isinstance(value, list):
        _validation_error(pack_id, f"{field_name} 必须是对象数组")
    for index, item in enumerate(value):
        location = f"{field_name}[{index}]"
        if not isinstance(item, dict) or set(item) != {"source", "target", "aliases"}:
            _validation_error(
                pack_id, f"{location} 必须且只能包含 source、target、aliases"
            )
        sources = item["source"]
        target = item["target"]
        aliases = item["aliases"]
        if not isinstance(sources, list) or not sources:
            _validation_error(pack_id, f"{location}.source 必须是非空字符串数组")
        for source_index, source in enumerate(sources):
            if type(source) is not str or not source or source != source.strip():
                _validation_error(
                    pack_id,
                    f"{location}.source[{source_index}] 必须是非空、无首尾空白的字符串",
                )
        if type(target) is not str or not target or target != target.strip():
            _validation_error(
                pack_id, f"{location}.target 必须是非空、无首尾空白的字符串"
            )
        if not isinstance(aliases, list):
            _validation_error(pack_id, f"{location}.aliases 必须是字符串数组")
        for alias_index, alias in enumerate(aliases):
            if type(alias) is not str or not alias or alias != alias.strip():
                _validation_error(
                    pack_id,
                    f"{location}.aliases[{alias_index}] 必须是非空、无首尾空白的字符串",
                )


def _validate_profile_structure(profile: Any, expected_id: str) -> None:
    """Validate the subset of the Lumareel v2 schema emitted by this tool."""
    if not isinstance(profile, dict):
        _validation_error(expected_id, "顶层必须是对象")
    pack_id = expected_id
    if set(profile) != _TOP_LEVEL_KEYS:
        _validation_error(
            pack_id, "顶层字段必须且只能包含 version、id、name、description、match、stages"
        )
    if type(profile["version"]) is not int or profile["version"] != 2:
        _validation_error(pack_id, "version 必须是整数 2")
    pid = profile["id"]
    if type(pid) is not str or not pid or not ID_PATTERN.fullmatch(pid):
        _validation_error(pack_id, "id 为空或含非法字符")
    if pid.startswith("builtin."):
        _validation_error(pack_id, "id 使用了保留前缀 builtin.")
    if pid != expected_id:
        _validation_error(pack_id, "id 与预期值不一致")
    for key in ("name", "description"):
        value = profile[key]
        if type(value) is not str or not value.strip():
            _validation_error(pack_id, f"{key} 必须是非空字符串")

    match = profile["match"]
    if not isinstance(match, dict) or set(match) != {"filenameKeywords", "priority"}:
        _validation_error(pack_id, "match 必须且只能包含 filenameKeywords、priority")
    keywords = match["filenameKeywords"]
    if not isinstance(keywords, list):
        _validation_error(pack_id, "match.filenameKeywords 必须是字符串数组")
    for index, keyword in enumerate(keywords):
        if type(keyword) is not str or not keyword.strip():
            _validation_error(
                pack_id, f"match.filenameKeywords[{index}] 必须是非空字符串"
            )
    if type(match["priority"]) is not int:
        _validation_error(pack_id, "match.priority 必须是整数")

    stages = profile["stages"]
    if not isinstance(stages, dict) or not stages:
        _validation_error(pack_id, "stages 必须是非空对象")
    unknown_stages = set(stages) - set(_STAGE_FIELDS)
    if unknown_stages:
        _validation_error(pack_id, "stages 含未知阶段")
    for stage_name, stage in stages.items():
        if not isinstance(stage, dict) or not stage:
            _validation_error(pack_id, f"stages.{stage_name} 必须是非空对象")
        unknown_fields = set(stage) - _STAGE_FIELDS[stage_name]
        if unknown_fields:
            _validation_error(pack_id, f"stages.{stage_name} 含未知字段")
        for field_name, value in stage.items():
            location = f"stages.{stage_name}.{field_name}"
            if field_name in ("stripPatterns", "dropPatterns"):
                _validate_nonempty_string_list(value, pack_id, location)
                for index, pattern in enumerate(value):
                    try:
                        re.compile(pattern)
                    except re.error as exc:
                        raise ToolError(
                            f"生成配置校验失败（{pack_id}）：{location}[{index}] 无法由 "
                            "Python re.compile 预检。"
                        ) from exc
            elif field_name == "noisePhrases":
                _validate_nonempty_string_list(value, pack_id, location)
            elif field_name in ("sourceReplacements", "translationReplacements"):
                _validate_replacements(value, pack_id, location)
            elif field_name == "glossary":
                _validate_glossary(value, pack_id, location)
            elif field_name in ("userPrompt", "promptSuffix"):
                if type(value) is not str:
                    _validation_error(pack_id, f"{location} 必须是字符串")


def _encode_profile(profile: dict[str, Any], expected_id: str) -> str:
    _validate_profile_structure(profile, expected_id)
    try:
        text = json.dumps(
            profile,
            ensure_ascii=False,
            indent=2,
            allow_nan=False,
        )
    except (TypeError, ValueError) as exc:
        raise ToolError(f"生成配置校验失败（{expected_id}）：JSON 编码失败。") from exc
    text += "\n"
    try:
        decoded = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ToolError(
            f"生成配置校验失败（{expected_id}）：JSON 往返解析失败。"
        ) from exc
    if decoded != profile:
        raise ToolError(
            f"生成配置校验失败（{expected_id}）：JSON 往返解析后内容不一致。"
        )
    try:
        text.encode("utf-8")
    except UnicodeEncodeError as exc:
        raise ToolError(
            f"生成配置校验失败（{expected_id}）：包含无法编码为 UTF-8 的字符。"
        ) from exc
    return text


def _locate_table(
    root: Path,
    override: str | None,
    relative_locations: Sequence[str],
    label: str,
    flag: str,
    *,
    required: bool,
) -> Path | None:
    if override is not None:
        candidate = _expand_cli_path(override)
        if candidate.is_file():
            return candidate
        if required:
            raise ToolError(f"找不到{label}：{candidate}（由 {flag} 指定）。")
        return None
    tried: list[str] = []
    for relative in relative_locations:
        candidate = (root / relative).resolve()
        tried.append(str(candidate))
        if candidate.is_file():
            return candidate
    if required:
        raise ToolError(
            f"找不到{label}；已查找：{'、'.join(tried)}。"
            f"请检查 --transub-root，或用 {flag} 显式指定文件。"
        )
    return None


def _assert_entry_accounting(result: PackResult) -> None:
    skipped = sum(result.skipped.values())
    if result.total != result.converted + skipped:
        raise ToolError(
            f"内部错误：{result.key} 的条目计数不一致"
            f"（读取 {result.total}，转换 {result.converted}，跳过 {skipped}）。"
        )


def build_asr_pack(source_path: Path, pack_id: str, case_sensitive: bool) -> PackResult:
    raw = _read_json_file(source_path)
    result = PackResult(key="asr-fixes-ja", pack_id=pack_id, source_path=source_path)
    if not isinstance(raw, list):
        raise ToolError(
            "ASR 修正表格式不符合预期：顶层应为条目数组"
            f"（实际为 {_type_name(raw)}）。"
        )
    result.total = len(raw)
    seen_sources: set[str] = set()
    replacements: list[dict[str, Any]] = []

    for index, item in enumerate(raw):
        reason: str | None = None
        if not isinstance(item, dict):
            reason = "invalid_entry"
        else:
            source = item.get("from")
            target = item.get("to")
            if type(source) is not str or type(target) is not str:
                reason = "invalid_types"
            elif source.strip() == "":
                reason = "empty_source"
            elif target.strip() == "":
                reason = "empty_target"
            elif source == target:
                reason = "noop"
            elif source in seen_sources:
                reason = "duplicate_source"
            elif _has_zero_backref(target):
                reason = "unsupported_replacement"
            else:
                rule, check = _make_literal_rule(
                    source, target, case_sensitive, f"sourceReplacements[{index}]"
                )
                seen_sources.add(source)
                replacements.append(rule)
                result.checks.append(check)
                result.converted += 1
        if reason is not None:
            result.skipped[reason] += 1

    _assert_entry_accounting(result)
    if not replacements:
        raise ToolError(
            "ASR 修正表没有可用条目"
            f"（读取 {result.total} 条；跳过：{_format_counts(result.skipped)}）；"
            "未写入任何文件。"
        )

    if result.skipped.get("unsupported_replacement"):
        count = result.skipped["unsupported_replacement"]
        result.notes.append(
            f"{count} 条替换文本含 $0/${0} 形式，Lumareel 会把它解释为整段匹配，已跳过。"
        )

    profile = _make_profile(
        pack_id,
        "Transub 通用日语 ASR 修正（识别原文）",
        ASR_DESCRIPTION,
        {"recognize": {"sourceReplacements": replacements}},
    )
    result.profile = profile
    result.rules = len(replacements)
    result.json_text = _encode_profile(profile, pack_id)
    return result


def build_names_pack(source_path: Path, pack_id: str) -> PackResult:
    raw = _read_json_file(source_path)
    result = PackResult(key="names-ja-zh", pack_id=pack_id, source_path=source_path)
    if not isinstance(raw, list):
        raise ToolError(
            "名称修正表格式不符合预期：顶层应为条目数组"
            f"（实际为 {_type_name(raw)}）。"
        )
    result.total = len(raw)
    source_to_target: dict[str, str] = {}
    alias_to_target: dict[str, str] = {}
    glossary: list[dict[str, Any]] = []

    for item in raw:
        reason: str | None = None
        sources: list[str] = []
        target = ""
        aliases: list[str] = []
        if not isinstance(item, dict):
            reason = "invalid_entry"
        else:
            raw_ja = item.get("ja")
            if isinstance(raw_ja, str):
                ja_items = [raw_ja]
            elif isinstance(raw_ja, list):
                ja_items = raw_ja
            else:
                ja_items = []
                reason = "invalid_source"
            if reason is None:
                if any(type(term) is not str for term in ja_items):
                    reason = "invalid_source"
                else:
                    sources = _dedupe_trimmed(ja_items)
                    if not sources:
                        reason = "empty_source"

            if reason is None:
                raw_zh = item.get("zh")
                if type(raw_zh) is not str:
                    reason = "invalid_target"
                else:
                    target = raw_zh.strip()
                    if not target:
                        reason = "empty_target"

            if reason is None:
                raw_aliases = item.get("aliases")
                if raw_aliases is None:
                    alias_items: list[Any] = []
                elif isinstance(raw_aliases, str):
                    alias_items = [raw_aliases]
                elif isinstance(raw_aliases, list):
                    alias_items = raw_aliases
                else:
                    alias_items = []
                    reason = "invalid_aliases"
                if reason is None:
                    if any(type(alias) is not str for alias in alias_items):
                        reason = "invalid_aliases"
                    else:
                        aliases = _dedupe_trimmed(alias_items)

            if reason is None:
                overlapping = [term for term in sources if term in source_to_target]
                if overlapping:
                    if any(source_to_target[term] != target for term in overlapping):
                        reason = "source_conflict"
                    else:
                        reason = "duplicate"

            if reason is None:
                for alias in aliases:
                    existing_target = alias_to_target.get(alias)
                    if existing_target is not None and existing_target != target:
                        reason = "alias_conflict"
                        break

        if reason is not None:
            result.skipped[reason] += 1
            continue

        for term in sources:
            source_to_target[term] = target
        for alias in aliases:
            alias_to_target[alias] = target
        glossary.append(
            {"source": sources, "target": target, "aliases": aliases}
        )
        result.converted += 1
        result.source_terms += len(sources)
        result.aliases += len(aliases)

    _assert_entry_accounting(result)
    if not glossary:
        raise ToolError(
            "名称修正表没有可用条目"
            f"（读取 {result.total} 条；跳过：{_format_counts(result.skipped)}）；"
            "未写入任何文件。"
        )

    profile = _make_profile(
        pack_id,
        "Transub 名称术语表（日语→简体中文）",
        NAMES_DESCRIPTION,
        {"translate": {"glossary": glossary}},
    )
    result.profile = profile
    result.rules = len(glossary)
    result.json_text = _encode_profile(profile, pack_id)
    return result


def _extract_user_entries(raw: Any) -> list[Any]:
    if isinstance(raw, list):
        return raw
    if isinstance(raw, dict):
        present = [key for key in ("entries", "glossary", "terms") if key in raw]
        if present:
            list_keys = [key for key in present if isinstance(raw[key], list)]
            if len(list_keys) == 1:
                return raw[list_keys[0]]
            raise ToolError(
                "用户术语表格式不受支持：包装字段 entries/glossary/terms 必须唯一且为数组。"
            )
        if "canonical" in raw:
            return [raw]
    raise ToolError(
        "用户术语表格式不受支持：顶层应为条目数组、单个条目对象，"
        "或含 entries/glossary/terms 数组的对象。"
    )


def _literal_patterns_overlap(
    first: str,
    first_case_sensitive: bool,
    second: str,
    second_case_sensitive: bool,
) -> bool:
    if first == second:
        return True
    if not first_case_sensitive or not second_case_sensitive:
        return first.casefold() == second.casefold()
    return False


def _literal_matches_text(
    needle: str,
    case_sensitive: bool,
    haystack: str,
) -> bool:
    if case_sensitive:
        return needle in haystack
    return needle.casefold() in haystack.casefold()


def _user_language_note(target_lang: str) -> str:
    if target_lang == "zh-Hans":
        return (
            "用户术语表没有目标语言元数据；请确认 canonical/aliases 与当前译文"
            "（zh-Hans）一致。"
        )
    return (
        "用户术语表没有目标语言元数据，本工具无法验证适用性；"
        f"当前 --target-lang={target_lang}，仍按原样生成。"
        f"若 canonical/aliases 不适用于 {target_lang}，请勿启用本包。"
    )


def build_user_pack(
    source_path: Path,
    pack_id: str,
    target_lang: str,
) -> PackResult:
    raw = _read_json_file(source_path)
    raw_entries = _extract_user_entries(raw)
    result = PackResult(key="user-glossary", pack_id=pack_id, source_path=source_path)
    result.total = len(raw_entries)
    result.notes.append(_user_language_note(target_lang))

    parsed: list[_UserEntry] = []
    for index, item in enumerate(raw_entries):
        reason: str | None = None
        if not isinstance(item, dict):
            reason = "invalid_entry"
        else:
            enabled = item["enabled"] if "enabled" in item else True
            if type(enabled) is not bool:
                reason = "invalid_enabled"
            elif not enabled:
                reason = "enabled_false"

        canonical = ""
        case_sensitive = True
        usable_aliases: list[str] = []
        if reason is None:
            raw_canonical = item.get("canonical")
            if type(raw_canonical) is not str:
                reason = "invalid_canonical"
            else:
                canonical = raw_canonical.strip()
                if not canonical:
                    reason = "empty_canonical"
                elif _has_zero_backref(canonical):
                    reason = "unsupported_replacement"

        if reason is None:
            raw_case = item["caseSensitive"] if "caseSensitive" in item else True
            if type(raw_case) is not bool:
                reason = "invalid_case_sensitive"
            else:
                case_sensitive = raw_case

        if reason is None:
            raw_aliases = item.get("aliases")
            if raw_aliases is None:
                alias_items: list[Any] = []
            elif isinstance(raw_aliases, str):
                alias_items = [raw_aliases]
            elif isinstance(raw_aliases, list):
                alias_items = raw_aliases
            else:
                alias_items = []
                reason = "invalid_aliases"
            if reason is None:
                if any(type(alias) is not str for alias in alias_items):
                    reason = "invalid_aliases"
                else:
                    cleaned_aliases = _dedupe_trimmed(alias_items)
                    if not cleaned_aliases:
                        reason = "empty_aliases"
                    else:
                        for alias in cleaned_aliases:
                            if alias == canonical:
                                result.rule_skips["alias_noop"] += 1
                            else:
                                usable_aliases.append(alias)
                        if not usable_aliases:
                            reason = "no_usable_alias"

        if reason is not None:
            result.skipped[reason] += 1
            continue

        parsed.append(
            _UserEntry(
                index=index,
                canonical=canonical,
                aliases=usable_aliases,
                case_sensitive=case_sensitive,
            )
        )

    candidates: list[_UserRule] = []
    for entry in parsed:
        for alias in entry.aliases:
            candidates.append(
                _UserRule(
                    order=len(candidates),
                    entry_index=entry.index,
                    alias=alias,
                    canonical=entry.canonical,
                    case_sensitive=entry.case_sensitive,
                )
            )

    # 1) Resolve the same alias mapping to different canonical values.
    active: list[_UserRule] = []
    for candidate in candidates:
        duplicate_or_conflict = False
        for existing in active:
            if _literal_patterns_overlap(
                candidate.alias,
                candidate.case_sensitive,
                existing.alias,
                existing.case_sensitive,
            ):
                if candidate.canonical == existing.canonical:
                    result.rule_skips["alias_duplicate"] += 1
                else:
                    result.rule_skips["alias_rule_conflict"] += 1
                duplicate_or_conflict = True
                break
        if not duplicate_or_conflict:
            active.append(candidate)

    # 2) Global replacements can also rewrite canonical text that is already
    #    present in the input or that was produced by an earlier rule. Drop
    #    rules whose alias pattern matches a canonical string, one at a time
    #    and re-checking after each removal. The only safe self-match is a
    #    case-insensitive alias that differs from its own canonical only by
    #    case: replacing that canonical with itself is a no-op.
    while True:
        drop_index: int | None = None
        for rule_index, rule in enumerate(active):
            conflicts = False
            for other_index, other in enumerate(active):
                if rule_index == other_index:
                    continue
                if _literal_matches_text(
                    rule.alias, rule.case_sensitive, other.canonical
                ):
                    conflicts = True
                    break
            if not conflicts and _literal_matches_text(
                rule.alias, rule.case_sensitive, rule.canonical
            ):
                case_only_self = (
                    not rule.case_sensitive
                    and rule.alias.casefold() == rule.canonical.casefold()
                )
                conflicts = not case_only_self
            if conflicts:
                drop_index = rule_index
                break
        if drop_index is None:
            break
        active.pop(drop_index)
        result.rule_skips["canonical_overlap"] += 1

    converted_entries = {rule.entry_index for rule in active}
    for entry in parsed:
        if entry.index in converted_entries:
            result.converted += 1
        else:
            result.skipped["no_usable_rule"] += 1
    _assert_entry_accounting(result)

    # Longer aliases first prevents a shorter alias from consuming part of a
    # longer alias in the source text. Equal-length aliases keep input order.
    active.sort(key=lambda rule: (-len(rule.alias), rule.order))
    result.rules = len(active)

    if not active:
        result.skip_reason = "没有启用且可用的别名替换规则，未生成配置"
        return result

    replacements: list[dict[str, Any]] = []
    for rule in active:
        encoded_rule, check = _make_literal_rule(
            rule.alias,
            rule.canonical,
            rule.case_sensitive,
            f"translationReplacements[{len(replacements)}]",
        )
        replacements.append(encoded_rule)
        result.checks.append(check)

    profile = _make_profile(
        pack_id,
        "Transub 用户术语表（译后规范化）",
        USER_DESCRIPTION,
        {"postTranslate": {"translationReplacements": replacements}},
    )
    result.profile = profile
    result.json_text = _encode_profile(profile, pack_id)
    return result


def _resolve_dart_candidate(path: Path) -> str | None:
    if not path.is_file():
        return None
    if os.name == "nt" and path.suffix.lower() in {".bat", ".cmd"}:
        # Flutter's bin/dart.bat is a wrapper; prefer the real SDK executable so
        # subprocess can launch it without cmd.exe quoting surprises.
        sdk_exe = path.parent / "cache" / "dart-sdk" / "bin" / "dart.exe"
        if sdk_exe.is_file():
            return str(sdk_exe)
    return str(path)


def _find_dart() -> tuple[str | None, str]:
    configured = os.environ.get("DART", "").strip()
    if configured:
        candidate = Path(os.path.expandvars(configured)).expanduser()
        resolved = _resolve_dart_candidate(candidate)
        if resolved is not None:
            return resolved, ""
        found = shutil.which(configured)
        if found:
            resolved = _resolve_dart_candidate(Path(found))
            if resolved is not None:
                return resolved, ""
        return None, f"环境变量 DART 指向的 Dart 不存在或不可执行：{configured}"
    found = shutil.which("dart")
    if found:
        resolved = _resolve_dart_candidate(Path(found))
        if resolved is not None:
            return resolved, ""
    return None, "PATH 中找不到 dart，且未设置 DART"


def _dart_command(dart: str, script: Path) -> list[str]:
    if os.name == "nt" and Path(dart).suffix.lower() in {".bat", ".cmd"}:
        return ["cmd.exe", "/d", "/s", "/c", dart, str(script)]
    return [dart, str(script)]


_DART_CHECK_SCRIPT = r"""
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final raw = await stdin.transform(utf8.decoder).join();
  final rules = jsonDecode(raw) as List<dynamic>;
  var checked = 0;
  for (var i = 0; i < rules.length; i++) {
    final item = rules[i] as Map<String, dynamic>;
    final pattern = item['pattern'] as String;
    final source = item['source'] as String;
    final caseSensitive = item['caseSensitive'] as bool;
    try {
      final expression = RegExp(pattern, caseSensitive: caseSensitive);
      final match = expression.firstMatch(source);
      if (match == null || match.group(0) != source || match.groupCount != 0) {
        stderr.writeln('DART_CHECK_LITERAL_MISMATCH index=$i');
        exitCode = 2;
        return;
      }
      checked++;
    } catch (_) {
      stderr.writeln('DART_CHECK_REGEX_ERROR index=$i');
      exitCode = 3;
      return;
    }
  }
  stdout.writeln(jsonEncode({'checked': checked}));
}
"""


def _run_dart_check(checks: Sequence[RuleCheck]) -> DartCheckOutcome:
    if not checks:
        return DartCheckOutcome(status="passed", checked=0)
    dart, detail = _find_dart()
    if dart is None:
        return DartCheckOutcome(status="unavailable", detail=detail)
    payload = json.dumps(
        [
            {
                "pattern": check.pattern,
                "source": check.source,
                "caseSensitive": check.case_sensitive,
            }
            for check in checks
        ],
        ensure_ascii=False,
    )
    try:
        with tempfile.TemporaryDirectory(prefix="lumareel_transub_dart_") as temp_dir:
            script = Path(temp_dir) / "check.dart"
            script.write_text(_DART_CHECK_SCRIPT.strip() + "\n", encoding="utf-8")
            try:
                completed = subprocess.run(
                    _dart_command(dart, script),
                    input=payload,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    capture_output=True,
                    timeout=180,
                    check=False,
                )
            except (OSError, subprocess.TimeoutExpired) as exc:
                raise ToolError(
                    "Dart RegExp 校验无法完成（Dart 进程启动失败或超时）；"
                    "未写入任何输出文件。"
                ) from exc
    except OSError as exc:
        raise ToolError("Dart RegExp 校验无法创建临时脚本；未写入任何输出文件。") from exc

    if completed.returncode != 0:
        safe_marker = ""
        for line in (completed.stderr or "").splitlines():
            if line.startswith("DART_CHECK_"):
                safe_marker = line.strip()
                break
        if safe_marker:
            raise ToolError(
                f"Dart RegExp 校验失败（{safe_marker}）；未写入任何输出文件。"
            )
        raise ToolError(
            f"Dart RegExp 校验进程失败（退出码 {completed.returncode}）；"
            "未写入任何输出文件。"
        )
    try:
        decoded = json.loads(completed.stdout.strip())
        checked = int(decoded["checked"])
    except (ValueError, KeyError, TypeError) as exc:
        raise ToolError(
            "Dart RegExp 校验输出无法解析；未写入任何输出文件。"
        ) from exc
    if checked != len(checks):
        raise ToolError(
            f"Dart RegExp 校验数量不一致（预期 {len(checks)}，实际 {checked}）；"
            "未写入任何输出文件。"
        )
    return DartCheckOutcome(status="passed", checked=checked)


def _scan_existing_profile_ids(out_dir: Path) -> tuple[dict[str, Path], int]:
    id_to_path: dict[str, Path] = {}
    unparsed = 0
    if not out_dir.exists():
        return id_to_path, unparsed
    try:
        entries = sorted(out_dir.iterdir(), key=lambda entry: entry.name)
    except OSError as exc:
        raise ToolError(
            f"无法列出输出目录 {out_dir}（{exc.strerror or 'I/O 错误'}）。"
        ) from exc
    for entry in entries:
        if entry.suffix.lower() != ".json" or not entry.is_file():
            continue
        try:
            data = json.loads(entry.read_text(encoding="utf-8-sig"))
        except (OSError, UnicodeError, json.JSONDecodeError):
            unparsed += 1
            continue
        if not isinstance(data, dict):
            continue
        raw_id = data.get("id")
        if type(raw_id) is not str:
            continue
        identifier = raw_id.strip()
        if identifier and identifier not in id_to_path:
            id_to_path[identifier] = entry.resolve()
    return id_to_path, unparsed


def _plan_writes(
    results: Sequence[PackResult],
    out_dir: Path,
    *,
    force: bool,
    backup: bool,
) -> tuple[list[PlannedWrite], int]:
    active = [result for result in results if result.profile is not None]
    seen_ids: set[str] = set()
    for result in active:
        if not result.pack_id or result.pack_id in seen_ids:
            raise ToolError("内部错误：待写入配置的 id 为空或重复。")
        seen_ids.add(result.pack_id)
        if result.json_text is None:
            raise ToolError("内部错误：待写入配置缺少已校验的 JSON。")

    id_to_path, unparsed = _scan_existing_profile_ids(out_dir)
    conflicts: list[str] = []
    plans: list[PlannedWrite] = []
    for result in active:
        target = out_dir / f"{result.pack_id}.json"
        other = id_to_path.get(result.pack_id)
        if other is not None and other.resolve() != target.resolve():
            conflicts.append(
                f"id {result.pack_id} 已被其它文件占用：{other}"
                "（为防误改其它配置，--force 也不会处理它；请先手动处理）"
            )
        occupied = target.exists() or target.is_symlink()
        if target.exists() and target.is_dir():
            conflicts.append(f"目标路径是目录，无法作为输出文件：{target}")
        elif occupied and not force:
            conflicts.append(
                f"目标已存在：{target}（默认拒绝覆盖；确认覆盖请加 --force，"
                "并建议同时加 --backup）"
            )
        plans.append(
            PlannedWrite(
                result=result,
                target=target,
                target_exists=occupied,
                make_backup=backup,
            )
        )
    if conflicts:
        raise ToolError(
            "输出冲突，未写入任何文件：\n  - " + "\n  - ".join(conflicts)
        )
    return plans, unparsed


def _next_backup_path(target: Path, stamp: str) -> Path:
    candidate = target.with_name(f"{target.name}.bak-{stamp}")
    counter = 1
    while candidate.exists() or candidate.is_symlink():
        candidate = target.with_name(f"{target.name}.bak-{stamp}-{counter}")
        counter += 1
    return candidate


def _write_outputs(plans: Sequence[PlannedWrite], out_dir: Path) -> None:
    if not plans:
        return
    try:
        out_dir.mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        raise ToolError(
            f"无法创建输出目录 {out_dir}（{exc.strerror or 'I/O 错误'}）。"
        ) from exc

    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    pending: dict[str, Path] = {}
    try:
        for plan in plans:
            result = plan.result
            if result.json_text is None:
                raise ToolError("内部错误：待写入配置缺少 JSON 文本。")
            fd, tmp_name = tempfile.mkstemp(
                prefix=f".{result.pack_id}.",
                suffix=".tmp",
                dir=str(out_dir),
            )
            temp_path = Path(tmp_name)
            pending[str(plan.target)] = temp_path
            try:
                with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
                    handle.write(result.json_text)
                    handle.flush()
                    os.fsync(handle.fileno())
            except OSError as exc:
                raise ToolError(
                    f"无法写入输出临时文件（{exc.strerror or 'I/O 错误'}）；"
                    "未覆盖任何目标文件。"
                ) from exc
            try:
                with temp_path.open("r", encoding="utf-8") as handle:
                    written_profile = json.load(handle)
            except (OSError, json.JSONDecodeError) as exc:
                raise ToolError(
                    "输出临时文件回读校验失败；未覆盖任何目标文件。"
                ) from exc
            if written_profile != result.profile:
                raise ToolError(
                    "输出临时文件回读内容不一致；未覆盖任何目标文件。"
                )

        for plan in plans:
            if plan.target_exists and plan.make_backup:
                backup_path = _next_backup_path(plan.target, stamp)
                try:
                    shutil.copy2(plan.target, backup_path)
                except OSError as exc:
                    raise ToolError(
                        f"备份失败：{backup_path}（{exc.strerror or 'I/O 错误'}）；"
                        "未覆盖任何目标文件。"
                    ) from exc
                if not backup_path.is_file():
                    raise ToolError(
                        f"备份未生成：{backup_path}；未覆盖任何目标文件。"
                    )
                plan.backup_path = backup_path

        for plan in plans:
            temp_path = pending.pop(str(plan.target), None)
            if temp_path is None:
                raise ToolError("内部错误：缺少待替换的临时输出文件。")
            try:
                os.replace(temp_path, plan.target)
            except OSError as exc:
                pending[str(plan.target)] = temp_path
                raise ToolError(
                    f"写入目标失败：{plan.target}（{exc.strerror or 'I/O 错误'}）。"
                    "部分文件可能已写入；如有备份，请检查备份后重试。"
                ) from exc
    finally:
        for temp_path in pending.values():
            try:
                temp_path.unlink(missing_ok=True)
            except OSError:
                pass


def _action_text(plan: PlannedWrite, dry_run: bool) -> str:
    if dry_run:
        if plan.target_exists:
            if plan.make_backup:
                return "将覆盖并先备份（需 --force --backup；dry-run 未写入）"
            return "将覆盖（需 --force；dry-run 未写入）"
        return "将新建（dry-run 未写入）"
    if plan.backup_path is not None:
        return f"覆盖（已先备份原文件 -> {plan.backup_path}）"
    if plan.target_exists:
        return "覆盖（--force，未备份）"
    return "新建"


def _print_summary(
    results: Sequence[PackResult],
    plans: Sequence[PlannedWrite],
    *,
    out_dir: Path,
    root: Path,
    target_lang: str,
    id_prefix: str,
    dry_run: bool,
    dart_outcome: DartCheckOutcome,
    unparsed_profiles: int,
) -> None:
    lines: list[str] = []
    lines.append("=== Transub 表格导入 Lumareel v2（只读）===")
    if dry_run:
        lines.append("模式：dry-run（只校验并打印；不写入输出或备份文件）")
    else:
        lines.append("模式：写入指定输出目录")
    lines.append(f"Transub 根目录：{root}")
    lines.append(f"目标语言：{target_lang}")
    lines.append(f"输出目录：{out_dir}")
    lines.append(f"ID 前缀：{id_prefix}")
    lines.append("")

    plan_by_id = {plan.result.pack_id: plan for plan in plans}
    for result in results:
        plan = plan_by_id.get(result.pack_id)
        if result.profile is not None and plan is not None:
            lines.append(f"[{result.key}] 生成 {result.pack_id}.json")
            if result.source_path is not None:
                lines.append(f"  来源：{result.source_path}")
            lines.append(
                f"  条目：读取 {result.total}，转换 {result.converted}，"
                f"跳过 {sum(result.skipped.values())}；规则/术语 {result.rules} 条"
            )
            if result.key == "names-ja-zh":
                lines.append(
                    f"  明细：glossary {result.rules} 条（source 词项 "
                    f"{result.source_terms}，aliases {result.aliases}）"
                )
            if result.skipped:
                lines.append(f"  跳过明细：{_format_counts(result.skipped)}")
            if result.rule_skips:
                lines.append(f"  规则跳过：{_format_counts(result.rule_skips)}")
            if result.key == "asr-fixes-ja":
                case_sensitive = (
                    "true" if result.checks and result.checks[0].case_sensitive else "false"
                )
                lines.append(
                    "  阶段：stages.recognize.sourceReplacements"
                    f"（保留原表顺序，caseSensitive={case_sensitive}）"
                )
            elif result.key == "names-ja-zh":
                lines.append(
                    "  阶段：stages.translate.glossary"
                    "（source=ja，target=zh，仅适用于 zh-Hans）"
                )
            else:
                lines.append(
                    "  阶段：stages.postTranslate.translationReplacements"
                    "（别名→canonical，按别名长度降序）"
                )
                if result.rule_skips:
                    lines.append(
                        "  说明：与 canonical 文本重叠的别名规则会被跳过，"
                        "避免全局替换改写已正确的术语。"
                    )
            for note in result.notes:
                lines.append(f"  提示：{note}")
            lines.append(f"  写入：{_action_text(plan, dry_run)}")
            lines.append("")
        else:
            if result.not_applicable:
                lines.append(f"[{result.key}] 跳过（不适用）")
            else:
                lines.append(f"[{result.key}] 跳过（未生成）")
            if result.source_path is not None:
                if result.not_applicable:
                    lines.append(f"  来源：{result.source_path}（未读取）")
                else:
                    lines.append(f"  来源：{result.source_path}")
            elif result.not_applicable:
                lines.append("  来源：未定位（未读取）")
            if not result.not_applicable:
                lines.append(
                    f"  条目：读取 {result.total}，转换 {result.converted}，"
                    f"跳过 {sum(result.skipped.values())}；规则/术语 {result.rules} 条"
                )
                if result.skipped:
                    lines.append(f"  跳过明细：{_format_counts(result.skipped)}")
                if result.rule_skips:
                    lines.append(f"  规则跳过：{_format_counts(result.rule_skips)}")
            if result.skip_reason:
                lines.append(f"  原因：{result.skip_reason}")
            for note in result.notes:
                lines.append(f"  提示：{note}")
            lines.append("  写入：跳过")
            lines.append("")

    literal_rules = sum(len(result.checks) for result in results if result.profile)
    glossary_items = sum(
        result.rules
        for result in results
        if result.key == "names-ja-zh" and result.profile is not None
    )
    lines.append(
        "校验：JSON 往返解析、字段类型、id 规则、文件名一致、Python re.compile "
        f"预检通过（替换规则 {literal_rules} 条、glossary {glossary_items} 条；"
        "替换规则均为无捕获组字面量）。"
    )
    if dart_outcome.status == "passed":
        lines.append(
            f"Dart 校验：通过（Dart RegExp 编译并字面匹配 {dart_outcome.checked} 条替换规则，"
            "确认零捕获组）。规则级校验不等同于 Lumareel 全量加载校验。"
        )
    elif dart_outcome.status == "unavailable":
        lines.append(
            f"Dart 校验：跳过（{dart_outcome.detail}）；未完成 Dart 级校验，"
            "最终以 Lumareel 加载校验为准。"
        )
    else:
        lines.append(
            "Dart 校验：未请求（可加 --dart-check）；Python 预检不等同于 Dart 全量校验，"
            "最终以 Lumareel 加载校验为准。"
        )
    if unparsed_profiles:
        lines.append(
            f"注意：输出目录中有 {unparsed_profiles} 个 .json 未能解析，"
            "未参与同 id 冲突检查（Lumareel 加载时也会跳过无效 JSON）。"
        )
    lines.append("说明：本摘要不输出词条内容；生成的 JSON 可能含私人词条，请勿提交到公开仓库。")
    lines.append("")

    active_count = len(plans)
    if dry_run:
        if active_count:
            lines.append(
                f"结果：校验与冲突检查通过；将写入 {active_count} 个配置（dry-run 未写入）。"
            )
        else:
            lines.append("结果：没有需要生成/写入的配置（dry-run）。")
    else:
        backups = sum(1 for plan in plans if plan.backup_path is not None)
        if active_count:
            lines.append(
                f"结果：已写入 {active_count} 个配置（其中备份原文件 {backups} 个）。"
            )
        else:
            lines.append("结果：没有需要写入的配置。")
    print("\n".join(lines))


def _build_parser() -> argparse.ArgumentParser:
    default_root = _default_transub_root()
    default_root_text = (
        str(default_root)
        if default_root is not None
        else r"%LOCALAPPDATA%\Programs\Transub Player（当前未设置 LOCALAPPDATA）"
    )
    parser = argparse.ArgumentParser(
        prog="import_transub_tables.py",
        description=(
            "只读导入 Transub Player 的可读表格，生成 Lumareel v2 私人字幕优化配置。\n"
            "不会读取 domain-pack.seal、settings.json/glossaryPath、日志、缓存或模型；"
            "不会写入 Transub 安装目录。"
        ),
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=(
            "示例（PowerShell）：\n"
            "  python tool/import_transub_tables.py --dry-run "
            "--out-dir \"$env:TEMP\\lumareel-transub-preview\"\n"
            "  python tool/import_transub_tables.py "
            "--out-dir \"$env:APPDATA\\com.lumareel\\lumareel\\subtitle_profiles\"\n"
            "  python tool/import_transub_tables.py --force --backup "
            "--user-glossary \"D:\\private\\user-glossary.json\" "
            "--out-dir \"$env:APPDATA\\com.lumareel\\lumareel\\subtitle_profiles\"\n"
            "详细说明见 docs/TRANSBUB_IMPORT.md。"
        ),
    )
    parser.add_argument(
        "--transub-root",
        default=str(default_root) if default_root is not None else None,
        metavar="DIR",
        help=(
            "Transub Player 安装目录（只读）。默认："
            f"{default_root_text}。"
        ),
    )
    parser.add_argument(
        "--out-dir",
        required=True,
        metavar="DIR",
        help=(
            "必填：输出目录（例如 Lumareel 的 subtitle_profiles 目录）。"
            "脚本不会自动使用真实用户目录；dry-run 也不创建此目录。"
        ),
    )
    parser.add_argument(
        "--target-lang",
        default=DEFAULT_TARGET_LANG,
        type=_normalize_target_lang,
        choices=TARGET_LANGS,
        metavar="LANG",
        help=(
            "当前字幕目标语言：zh-Hans（默认）、zh-Hant、en、ja。"
            "名称表仅在 zh-Hans 生成；ASR 表为源侧修正，所有目标语言都生成。"
        ),
    )
    parser.add_argument(
        "--id-prefix",
        default=DEFAULT_ID_PREFIX,
        metavar="PREFIX",
        help=(
            "配置 id 前缀（默认 private.transub）；最终 id 为 PREFIX.asr-fixes-ja、"
            "PREFIX.names-ja-zh、PREFIX.user-glossary。"
        ),
    )
    parser.add_argument(
        "--backup",
        action="store_true",
        help="覆盖已有同名目标文件前，先复制为 <文件名>.bak-<时间戳>；需与 --force 搭配才覆盖。",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="允许覆盖同名目标文件（默认拒绝）；不会处理其它文件名中的同 id 冲突。",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="只读取、转换、校验并模拟冲突检查，不写入输出或备份文件。",
    )
    parser.add_argument(
        "--user-glossary",
        metavar="PATH",
        help=(
            "显式提供的 Transub 用户术语表路径（仅此时读取，绝不从 settings.json "
            "自动加载）。支持条目数组、单条目对象或 entries/glossary/terms 包装。"
        ),
    )
    parser.add_argument(
        "--asr-fixes-file",
        metavar="PATH",
        help="显式覆盖通用日语 ASR 表路径；默认只在 Transub 根下查找已知文件名。",
    )
    parser.add_argument(
        "--names-file",
        metavar="PATH",
        help="显式覆盖名称表路径；默认只在 Transub 根下查找已知文件名。",
    )
    parser.add_argument(
        "--asr-case-sensitive",
        action="store_true",
        help="ASR 替换规则区分大小写（默认 false；日文通常不需要）。",
    )
    parser.add_argument(
        "--dart-check",
        action="store_true",
        help=(
            "尽力调用本地 Dart SDK 的 RegExp 校验每条替换规则（需 PATH 中有 dart，"
            "或设置 DART 指向 dart 可执行文件）。规则经 stdin 传入，临时脚本只含通用代码。"
        ),
    )
    return parser


def _run(args: argparse.Namespace) -> int:
    _validate_id_prefix(args.id_prefix)
    ids = _pack_ids(args.id_prefix)

    if args.transub_root is None:
        raise ToolError(
            "未设置 LOCALAPPDATA，无法推导默认 Transub 根目录；请用 --transub-root 显式指定。"
        )
    root = _expand_cli_path(args.transub_root)
    if not root.exists():
        raise ToolError(f"Transub 根目录不存在：{root}")
    if not root.is_dir():
        raise ToolError(f"Transub 根路径不是目录：{root}")

    if not args.out_dir or not args.out_dir.strip():
        raise ToolError("--out-dir 不能为空。")
    out_dir = _expand_cli_path(args.out_dir)
    if _is_within(out_dir, root):
        raise ToolError(
            "拒绝将 --out-dir 指向 Transub 安装目录或其子目录；Transub 必须保持只读。"
        )
    if out_dir.exists() and not out_dir.is_dir():
        raise ToolError(f"--out-dir 已存在但不是目录：{out_dir}")

    target_lang = args.target_lang
    names_applicable = target_lang == "zh-Hans"

    asr_path = _locate_table(
        root,
        args.asr_fixes_file,
        ASR_TABLE_LOCATIONS,
        "通用日语 ASR 修正表",
        "--asr-fixes-file",
        required=True,
    )
    names_path = _locate_table(
        root,
        args.names_file,
        NAMES_TABLE_LOCATIONS,
        "日语名称修正表",
        "--names-file",
        required=names_applicable,
    )
    if asr_path is None:
        raise ToolError("内部错误：未定位到 ASR 表。")

    user_path: Path | None = None
    if args.user_glossary is not None:
        if not args.user_glossary.strip():
            raise ToolError("--user-glossary 不能为空字符串。")
        user_path = _expand_cli_path(args.user_glossary)
        if not user_path.exists():
            raise ToolError(f"找不到 --user-glossary 指定的文件：{user_path}")
        if not user_path.is_file():
            raise ToolError(f"--user-glossary 不是文件：{user_path}")

    results: list[PackResult] = []
    results.append(
        build_asr_pack(asr_path, ids["asr-fixes-ja"], args.asr_case_sensitive)
    )

    if names_applicable:
        if names_path is None:
            raise ToolError("内部错误：目标语言需要名称表，但未定位到文件。")
        names_result = build_names_pack(names_path, ids["names-ja-zh"])
    else:
        names_result = PackResult(
            key="names-ja-zh",
            pack_id=ids["names-ja-zh"],
            source_path=names_path,
            not_applicable=True,
            skip_reason=(
                f"名称表仅适用于 --target-lang zh-Hans；当前目标语言为 {target_lang}。"
                "源表只有 zh 字段且未做简繁转换，因此跳过（未读取）。"
            ),
        )
    results.append(names_result)

    if user_path is not None:
        results.append(build_user_pack(user_path, ids["user-glossary"], target_lang))

    dart_outcome = DartCheckOutcome()
    if args.dart_check:
        active_checks = [
            check for result in results if result.profile is not None for check in result.checks
        ]
        dart_outcome = _run_dart_check(active_checks)

    plans, unparsed_profiles = _plan_writes(
        results,
        out_dir,
        force=args.force,
        backup=args.backup,
    )

    if args.dry_run:
        _print_summary(
            results,
            plans,
            out_dir=out_dir,
            root=root,
            target_lang=target_lang,
            id_prefix=args.id_prefix,
            dry_run=True,
            dart_outcome=dart_outcome,
            unparsed_profiles=unparsed_profiles,
        )
        return 0

    _write_outputs(plans, out_dir)
    _print_summary(
        results,
        plans,
        out_dir=out_dir,
        root=root,
        target_lang=target_lang,
        id_prefix=args.id_prefix,
        dry_run=False,
        dart_outcome=dart_outcome,
        unparsed_profiles=unparsed_profiles,
    )
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    _configure_stdio()
    parser = _build_parser()
    args = parser.parse_args(argv)
    try:
        return _run(args)
    except ToolError as exc:
        print(f"错误：{exc}", file=sys.stderr)
        return 1
    except OSError as exc:
        print(f"错误：文件操作失败（{exc.strerror or 'I/O 错误'}）。", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("已中断；未替换尚未处理的目标文件。", file=sys.stderr)
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
