// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/ai_config_guides.dart';
import '../services/resolver_rule_examples.dart';
import '../theme.dart';
import 'widgets.dart';

/// Pasted JSON import: non-coding users can copy a JSON block from an external
/// AI chat and import it without saving a file first. Validation is delegated
/// to the same functions used by file imports.
Future<bool> showPastedJsonImportDialog(
  BuildContext context, {
  required String title,
  required String hint,
  required String confirmLabel,
  required Future<String> Function(String rawJson) onImport,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _PastedJsonImportDialog(
      title: title,
      hint: hint,
      confirmLabel: confirmLabel,
      onImport: onImport,
      onClose: (result) => Navigator.of(dialogContext).pop(result),
    ),
  );
  return result ?? false;
}

class _PastedJsonImportDialog extends StatefulWidget {
  const _PastedJsonImportDialog({
    required this.title,
    required this.hint,
    required this.confirmLabel,
    required this.onImport,
    required this.onClose,
  });

  final String title;
  final String hint;
  final String confirmLabel;
  final Future<String> Function(String rawJson) onImport;
  final void Function(bool result) onClose;

  @override
  State<_PastedJsonImportDialog> createState() =>
      _PastedJsonImportDialogState();
}

class _PastedJsonImportDialogState extends State<_PastedJsonImportDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    if (_busy) return;
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请先粘贴 AI 返回的 JSON 内容');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onImport(raw);
      if (mounted) widget.onClose(true);
    } catch (exception) {
      if (mounted) {
        setState(
          () => _error = exception
              .toString()
              .replaceFirst('SubtitleProfileException: ', '')
              .replaceFirst('WebPlaybackException: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = (MediaQuery.sizeOf(context).height - 80)
        .clamp(360.0, 620.0)
        .toDouble();
    return Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 760, maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.content_paste_rounded,
                    size: 18,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    size: 30,
                    iconSize: 17,
                    onTap: _busy ? null : () => widget.onClose(false),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.hint,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: LColors.muted,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 9),
              Expanded(
                child: TextField(
                  key: const ValueKey('paste-json-field'),
                  controller: _controller,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: const TextStyle(
                    fontFamily: 'Consolas',
                    fontSize: 12,
                    height: 1.45,
                    color: LColors.text,
                  ),
                  decoration: InputDecoration(
                    hintText: '{ ... }',
                    hintStyle: const TextStyle(
                      color: LColors.muted2,
                      fontFamily: 'Consolas',
                    ),
                    alignLabelWithHint: true,
                    filled: true,
                    fillColor: const Color(0xFF0D1015),
                    contentPadding: const EdgeInsets.all(12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: LColors.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: LColors.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: LColors.accent),
                    ),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 7),
                SelectableText(
                  _error!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: LColors.danger,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 9),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '导入前会校验格式；规则和提示词的实际效果仍需在视频上验证。',
                      style: TextStyle(fontSize: 11, color: LColors.muted2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    label: '取消',
                    height: 32,
                    kind: LButtonKind.quiet,
                    onTap: _busy ? null : () => widget.onClose(false),
                  ),
                  const SizedBox(width: 6),
                  LButton(
                    key: const ValueKey('paste-json-import-confirm'),
                    label: _busy ? '校验并导入…' : widget.confirmLabel,
                    icon: Icons.check_rounded,
                    height: 32,
                    kind: LButtonKind.primary,
                    onTap: _busy ? null : _import,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared style for copyable AI/document text blocks.
class AiTextBlock extends StatelessWidget {
  const AiTextBlock({
    super.key,
    required this.text,
    this.fontSize = 11.5,
    this.maxHeight,
  });

  final String text;
  final double fontSize;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final block = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1015),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: LColors.line),
      ),
      child: SelectableText(
        text,
        style: TextStyle(
          fontFamily: 'Consolas',
          fontSize: fontSize,
          height: 1.55,
          color: const Color(0xFFD8DAD2),
        ),
      ),
    );
    if (maxHeight == null) return block;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight!),
      child: SingleChildScrollView(child: block),
    );
  }
}

/// Public standalone doc text used by the in-app "AI 配置说明 / 公开文档"
/// viewer. The repository docs are the source when running from a checkout;
/// the same content is bundled as Flutter assets so installed users can read
/// and copy it offline.
Future<String?> loadPublicGuideAsset(String assetPath) async {
  try {
    return await rootBundle.loadString(assetPath, cache: false);
  } catch (_) {
    return null;
  }
}

Future<void> copyTextWithFeedback(
  String text,
  void Function(String message, {bool error}) onMessage,
) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    onMessage('已复制到剪贴板');
  } catch (exception) {
    onMessage('复制失败：$exception', error: true);
  }
}

/// In-app resolver AI guide: schema, AI prompt, public doc, three JSON samples.
Future<void> showResolverAiGuideDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _ResolverAiGuideDialog(
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );
}

class _ResolverAiGuideDialog extends StatefulWidget {
  const _ResolverAiGuideDialog({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_ResolverAiGuideDialog> createState() => _ResolverAiGuideDialogState();
}

class _ResolverAiGuideDialogState extends State<_ResolverAiGuideDialog> {
  String? _message;
  bool _error = false;
  String? _docText;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDoc());
  }

  Future<void> _loadDoc() async {
    final doc = await loadPublicGuideAsset('assets/docs/RESOLVER_RULES.md');
    if (mounted) setState(() => _docText = doc);
  }

  void _notify(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _error = error;
    });
  }

  void _copy(String text) {
    unawaited(copyTextWithFeedback(text, _notify));
  }

  Future<void> _saveFile(String content, String suggestedName) async {
    try {
      final location = await getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON / 文本文档', extensions: ['json', 'md', 'txt']),
        ],
      );
      if (location == null) return;
      var target = location.path;
      if (suggestedName.endsWith('.json') &&
          !target.toLowerCase().endsWith('.json')) {
        target = '$target.json';
      }
      await File(target).writeAsString(content, flush: true);
      _notify('已保存：$target');
    } catch (exception) {
      _notify('保存失败：$exception', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = (MediaQuery.sizeOf(context).height - 56)
        .clamp(500.0, 800.0)
        .toDouble();
    return Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 880, maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 18,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '网页解析：AI 配置说明',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  LButton(
                    label: '复制 AI 提示词',
                    icon: Icons.content_copy_rounded,
                    height: 30,
                    onTap: () => _copy(ResolverAiGuide.copyPrompt),
                  ),
                  const SizedBox(width: 6),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    size: 30,
                    iconSize: 17,
                    onTap: widget.onClose,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Text(
                ResolverAiGuide.copySteps,
                style: TextStyle(
                  fontSize: 11.5,
                  color: LColors.muted,
                  height: 1.5,
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    _message!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _error ? LColors.danger : LColors.mint,
                    ),
                  ),
                ),
              const SizedBox(height: 7),
              const Divider(height: 1, color: LColors.line),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _AiSectionTitle(
                        '1. 给外部 AI 的提示词（复制后用）',
                        sub: '把最后几项占位换成你的网站情况。只返回 JSON；没有把握的字段不要编造。',
                      ),
                      AiTextBlock(text: ResolverAiGuide.copyPrompt),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: LButton(
                          label: '复制提示词',
                          icon: Icons.content_copy_rounded,
                          height: 28,
                          kind: LButtonKind.quiet,
                          onTap: () => _copy(ResolverAiGuide.copyPrompt),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const _AiSectionTitle(
                        '2. 字段速查与边界',
                        sub: ResolverAiGuide.fieldNotes,
                      ),
                      const SizedBox(height: 8),
                      const _AiSectionTitle(
                        '3. 完整 JSON 示例（可直接保存 / 复制后修改）',
                        sub: '示例只匹配 example.com；不要直接对真实站点启用未修改的示例。',
                      ),
                      for (final example in resolverRuleExamples) ...[
                        _ResolverAiExample(example: example, onCopy: _copy),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 4),
                      const _AiSectionTitle(
                        '4. 完整公开文档 RESOLVER_RULES.md（离线内置）',
                        sub: '可在下面查看、复制，或另存为 Markdown 给外部 AI；安装包也带同名文件。',
                      ),
                      _docText == null
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text(
                                '正在加载内置文档…',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: LColors.muted,
                                ),
                              ),
                            )
                          : AiTextBlock(text: _docText!, fontSize: 11),
                      if (_docText != null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              LButton(
                                label: '复制公开文档',
                                icon: Icons.content_copy_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () => _copy(_docText!),
                              ),
                              LButton(
                                label: '保存公开文档（.md）',
                                icon: Icons.save_alt_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () =>
                                    _saveFile(_docText!, 'RESOLVER_RULES.md'),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AiSectionTitle extends StatelessWidget {
  const _AiSectionTitle(this.title, {this.sub});

  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: LColors.accent,
            ),
          ),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                sub!,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: LColors.muted,
                  height: 1.55,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ResolverAiExample extends StatelessWidget {
  const _ResolverAiExample({required this.example, required this.onCopy});

  final ResolverRuleExample example;
  final void Function(String text) onCopy;

  Future<void> _save() async {
    try {
      final location = await getSaveLocation(
        suggestedName: example.fileName,
        acceptedTypeGroups: const [
          XTypeGroup(label: '网页解析规则包', extensions: ['json']),
        ],
      );
      if (location == null) return;
      var target = location.path;
      if (!target.toLowerCase().endsWith('.json')) target = '$target.json';
      await File(target).writeAsString(example.json, flush: true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  example.title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              LTag(label: example.id, color: LColors.accent),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            example.description,
            style: const TextStyle(
              fontSize: 11.2,
              color: LColors.muted,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 6),
          AiTextBlock(text: example.json, fontSize: 11),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              LButton(
                label: '复制 JSON',
                icon: Icons.copy_rounded,
                height: 28,
                kind: LButtonKind.quiet,
                onTap: () => onCopy(example.json),
              ),
              LButton(
                label: '保存为规则文件…',
                icon: Icons.save_alt_rounded,
                height: 28,
                onTap: _save,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// In-app subtitle profile AI guide: copy prompt, schema, three complete
/// examples and the offline Markdown doc.
Future<void> showSubtitleAiGuideDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _SubtitleAiGuideDialog(
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );
}

class _SubtitleAiGuideDialog extends StatefulWidget {
  const _SubtitleAiGuideDialog({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_SubtitleAiGuideDialog> createState() => _SubtitleAiGuideDialogState();
}

class _SubtitleAiGuideDialogState extends State<_SubtitleAiGuideDialog> {
  String? _message;
  bool _error = false;
  String? _docText;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDoc());
  }

  Future<void> _loadDoc() async {
    final doc = await loadPublicGuideAsset(
      'assets/docs/SUBTITLE_PROFILE_RULES.md',
    );
    if (mounted) setState(() => _docText = doc);
  }

  void _notify(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _error = error;
    });
  }

  void _copy(String text) {
    unawaited(copyTextWithFeedback(text, _notify));
  }

  Future<void> _saveFile(String content, String suggestedName) async {
    try {
      final location = await getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON / 文档', extensions: ['json', 'md']),
        ],
      );
      if (location == null) return;
      var target = location.path;
      if (suggestedName.endsWith('.json') &&
          !target.toLowerCase().endsWith('.json')) {
        target = '$target.json';
      }
      await File(target).writeAsString(content, flush: true);
      _notify('已保存：$target');
    } catch (exception) {
      _notify('保存失败：$exception', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = (MediaQuery.sizeOf(context).height - 56)
        .clamp(500.0, 800.0)
        .toDouble();
    final examples = [
      (
        '清理规则示例',
        '''{
  "version": 2,
  "id": "private.cleanup-demo",
  "name": "示例：清理台标与环境音",
  "stages": {
    "recognize": {
      "stripPatterns": ["^◆\\\\s*"],
      "noisePhrases": ["广告时间", "感谢收看"],
      "sourceReplacements": [
        {"pattern": "旧人名", "replacement": "标准人名"}
      ]
    },
    "translate": {},
    "postTranslate": {}
  }
}''',
      ),
      (
        '翻译风格与术语示例',
        '''{
  "version": 2,
  "id": "private.drama-style",
  "name": "示例：悬疑剧风格与术语",
  "stages": {
    "recognize": {},
    "translate": {
      "promptSuffix": "这是悬疑剧的紧张对白：译文要口语、简短、保留悬念；不要解释剧情。",
      "glossary": [
        {
          "source": ["示例术语", "示例术语别名"],
          "target": "标准译名",
          "aliases": ["常见误译"]
        }
      ]
    },
    "postTranslate": {}
  }
}''',
      ),
      (
        '校对与译后润色示例',
        '''{
  "version": 2,
  "id": "private.prompt-polish",
  "name": "示例：校对与润色",
  "stages": {
    "recognize": {
      "userPrompt": "修正同音错词并补全标点；不要改变原句语气，也不要翻译。"
    },
    "translate": {
      "promptSuffix": "使用自然、口语化的字幕语气。"
    },
    "postTranslate": {
      "userPrompt": "这是悬疑剧的紧张对白：只做必要修正，保持原译文的口语和悬念；不要解释剧情，也不要增删信息。"
    }
  }
}''',
      ),
    ];
    return Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 880, maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.translate_rounded,
                    size: 18,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '字幕优化：AI 配置说明',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  LButton(
                    label: '复制 AI 提示词',
                    icon: Icons.content_copy_rounded,
                    height: 30,
                    onTap: () => _copy(SubtitleAiGuide.copyPrompt),
                  ),
                  const SizedBox(width: 6),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    size: 30,
                    iconSize: 17,
                    onTap: widget.onClose,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Text(
                SubtitleAiGuide.copySteps,
                style: TextStyle(
                  fontSize: 11.5,
                  color: LColors.muted,
                  height: 1.5,
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    _message!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _error ? LColors.danger : LColors.mint,
                    ),
                  ),
                ),
              const SizedBox(height: 7),
              const Divider(height: 1, color: LColors.line),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _AiSectionTitle(
                        '1. 给外部 AI 的提示词（复制后用）',
                        sub: '把最后的占位改成你的视频类型、术语和风格要求。只返回 JSON。',
                      ),
                      AiTextBlock(text: SubtitleAiGuide.copyPrompt),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: LButton(
                          label: '复制提示词',
                          icon: Icons.content_copy_rounded,
                          height: 28,
                          kind: LButtonKind.quiet,
                          onTap: () => _copy(SubtitleAiGuide.copyPrompt),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const _AiSectionTitle(
                        '2. 字段与规则边界',
                        sub: SubtitleAiGuide.fieldNotes,
                      ),
                      const SizedBox(height: 8),
                      const _AiSectionTitle(
                        '3. 三个可直接修改的完整 JSON 示例',
                        sub: '每个示例都能作为独立配置导入；把 id 改成你自己的唯一 id。',
                      ),
                      for (final entry in examples) ...[
                        Text(
                          entry.$1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: LColors.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        AiTextBlock(text: entry.$2, fontSize: 11),
                        const SizedBox(height: 5),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              LButton(
                                label: '复制 JSON',
                                icon: Icons.copy_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () => _copy(entry.$2),
                              ),
                              LButton(
                                label: '保存为配置文件…',
                                icon: Icons.save_alt_rounded,
                                height: 28,
                                onTap: () => _saveFile(
                                  entry.$2,
                                  'my-${entry.$1.contains('清理')
                                      ? 'cleanup'
                                      : entry.$1.contains('翻译')
                                      ? 'style'
                                      : 'prompt'}-profile.json',
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      const _AiSectionTitle(
                        '4. 完整公开文档 SUBTITLE_PROFILE_RULES.md（离线内置）',
                        sub: '查看、复制或另存为 Markdown 给外部 AI。',
                      ),
                      _docText == null
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text(
                                '正在加载内置文档…',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: LColors.muted,
                                ),
                              ),
                            )
                          : AiTextBlock(text: _docText!, fontSize: 11),
                      if (_docText != null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              LButton(
                                label: '复制公开文档',
                                icon: Icons.content_copy_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () => _copy(_docText!),
                              ),
                              LButton(
                                label: '保存公开文档（.md）',
                                icon: Icons.save_alt_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () => _saveFile(
                                  _docText!,
                                  'SUBTITLE_PROFILE_RULES.md',
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
