// ignore_for_file: deprecated_member_use, use_build_context_synchronously

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_controller.dart';
import '../services/subtitle_filter.dart';
import '../services/subtitle_profile_store.dart';
import '../theme.dart';
import 'widgets.dart';

/// Subtitle optimization profile manager, mirroring the resolver rule-pack
/// dialog: profile cards with rule summaries, import / export / delete, reload,
/// open folder and an in-app schema guide.
Future<void> showSubtitleProfileDialog(
  BuildContext context,
  LumareelController controller, {
  String? mediaPath,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _SubtitleProfileDialog(
      controller: controller,
      mediaPath: mediaPath,
    ),
  );
}

class _SubtitleProfileDialog extends StatefulWidget {
  const _SubtitleProfileDialog({required this.controller, this.mediaPath});

  final LumareelController controller;
  final String? mediaPath;

  @override
  State<_SubtitleProfileDialog> createState() => _SubtitleProfileDialogState();
}

class _SubtitleProfileDialogState extends State<_SubtitleProfileDialog> {
  String? _message;
  bool _messageIsError = false;
  bool _busy = false;

  LumareelController get controller => widget.controller;

  void _showMessage(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = error;
    });
  }

  String _errorText(Object exception) =>
      exception.toString().replaceFirst('SubtitleProfileException: ', '');

  Future<void> _select(String id) async {
    if (_busy) return;
    await controller.setSubtitleProfile(id);
    if (mounted) setState(() {});
  }

  Future<void> _importProfile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      XFile? file;
      try {
        file = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(label: '字幕优化配置', extensions: ['json']),
          ],
          confirmButtonText: '导入优化配置',
        );
      } catch (exception) {
        _showMessage('无法打开文件选择器：$exception', error: true);
        return;
      }
      if (file == null) return;
      final importedId = await importSubtitleProfile(file.path);
      await controller.reloadSubtitleProfiles(announce: false);
      await controller.setSubtitleProfile(importedId);
      _showMessage('已导入并选用优化配置：$importedId');
    } catch (exception) {
      _showMessage('导入失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportProfile(SubtitleOptimizationProfile profile) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final location = await getSaveLocation(
        suggestedName: '${profile.id}.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: '字幕优化配置', extensions: ['json']),
        ],
        confirmButtonText: '导出优化配置',
      );
      if (location == null) return;
      var target = location.path;
      if (!target.toLowerCase().endsWith('.json')) target = '$target.json';
      final saved = await exportSubtitleProfile(profile.id, target);
      _showMessage('已导出优化配置：$saved');
    } catch (exception) {
      _showMessage('导出失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteProfile(SubtitleOptimizationProfile profile) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LColors.panel,
        title: const Text('删除字幕优化配置', style: TextStyle(fontSize: 16)),
        content: Text(
          '将从配置目录删除「${profile.name}」的 JSON 文件（${profile.id}.json）。此操作不可撤销；如果正在使用，会自动切回「自动匹配场景」。',
          style: const TextStyle(
            fontSize: 13,
            color: LColors.muted,
            height: 1.5,
          ),
        ),
        actions: [
          LButton(
            label: '取消',
            onTap: () => Navigator.of(dialogContext).pop(false),
          ),
          LButton(
            label: '删除',
            icon: Icons.delete_outline_rounded,
            kind: LButtonKind.primary,
            onTap: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await controller.deleteSubtitleProfile(profile.id);
      _showMessage('已删除优化配置：${profile.name}');
    } catch (exception) {
      _showMessage('删除失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await controller.reloadSubtitleProfiles(announce: false);
      _showMessage('已重新加载优化配置');
    } catch (exception) {
      _showMessage('重新加载失败：$exception', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = (MediaQuery.sizeOf(context).height - 72)
        .clamp(460.0, 760.0)
        .toDouble();
    return Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 780, maxHeight: maxHeight),
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final profiles = controller.subtitleProfiles;
            final mediaPath =
                widget.mediaPath ?? controller.current?.path ?? '';
            final resolved = controller.subtitleProfileForPath(mediaPath);
            final isAuto = controller.subtitleProfileId == subtitleProfileAutoId;
            final issues = controller.subtitleProfileIssues;
            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.tune_rounded,
                        size: 18,
                        color: LColors.accent,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '字幕优化配置',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      LTag(
                        label: '${profiles.length} 个配置',
                        color: LColors.muted,
                        dot: true,
                      ),
                      const Spacer(),
                      MiniIconButton(
                        icon: Icons.close_rounded,
                        tooltip: '关闭',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '一个场景一个 JSON，文件内按识别 / 翻译 / 译后三阶段配置。自动匹配按文件名关键词选场景，未命中用默认清理；手动选择某个配置则始终优先。配置只包含文本与正则规则，不执行代码。',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: LColors.muted2,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    children: [
                      LButton(
                        key: const ValueKey('subtitle-profile-import'),
                        label: '导入配置…',
                        icon: Icons.file_open_rounded,
                        height: 30,
                        kind: LButtonKind.primary,
                        onTap: _busy ? null : _importProfile,
                      ),
                      LButton(
                        label: '打开配置目录',
                        icon: Icons.folder_open_rounded,
                        height: 30,
                        onTap: controller.openSubtitleProfileFolder,
                      ),
                      LButton(
                        label: '刷新',
                        icon: Icons.refresh_rounded,
                        height: 30,
                        kind: LButtonKind.quiet,
                        onTap: _busy ? null : _reload,
                      ),
                      LButton(
                        label: '说明与示例',
                        icon: Icons.menu_book_rounded,
                        height: 30,
                        kind: LButtonKind.quiet,
                        onTap: () => showSubtitleProfileGuideDialog(
                          context,
                          controller,
                        ),
                      ),
                    ],
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: (_messageIsError ? LColors.danger : LColors.mint)
                            .withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: (_messageIsError
                                  ? LColors.danger
                                  : LColors.mint)
                              .withValues(alpha: 0.2),
                        ),
                      ),
                      child: SelectableText(
                        _message!,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: _messageIsError
                              ? LColors.danger
                              : LColors.mint,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: LColors.panelSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: LColors.line),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isAuto
                              ? Icons.auto_awesome_rounded
                              : Icons.push_pin_rounded,
                          size: 15,
                          color: LColors.accent,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            isAuto
                                ? (resolved.builtin
                                      ? '当前模式：自动匹配（未命中关键词 → 默认清理）'
                                      : '当前模式：自动匹配 → ${resolved.name}')
                                : '当前模式：手动选择「${resolved.name}」',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: LColors.text,
                            ),
                          ),
                        ),
                        Text(
                          '优化配置 ${controller.subtitleProfileId == subtitleProfileAutoId ? '自动匹配' : controller.subtitleProfileId}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: LColors.muted2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (issues.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Tooltip(
                      message: issues.join('\n'),
                      child: Text(
                        '配置问题（${issues.length}）：${issues.first}'
                        '${issues.length > 1 ? '（另有 ${issues.length - 1} 条）' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: LColors.amber,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(right: 2),
                      children: [
                        _AutoMatchCard(
                          selected: isAuto,
                          resolved: resolved,
                          onUse: () => _select(subtitleProfileAutoId),
                        ),
                        const SizedBox(height: 8),
                        for (final profile in profiles) ...[
                          if (profile.builtin)
                            _BuiltinProfileCard(
                              profile: profile,
                              selected: controller.subtitleProfileId == profile.id,
                              onUse: () => _select(profile.id),
                            )
                          else
                            _PrivateProfileCard(
                              profile: profile,
                              selected: controller.subtitleProfileId == profile.id,
                              busy: _busy,
                              onUse: () => _select(profile.id),
                              onExport: () => _exportProfile(profile),
                              onDelete: () => _deleteProfile(profile),
                            ),
                          const SizedBox(height: 8),
                        ],
                        if (!profiles.any((profile) => !profile.builtin))
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              '还没有私人配置。点「导入配置…」或「打开配置目录」放入 JSON；也可以点「说明与示例」查看字段与模板。',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: LColors.muted2,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '自动匹配按文件名（不含目录）小写包含关键词；同优先级按配置文件名排序。修改 JSON 后点刷新。',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: LColors.muted2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      LButton(
                        label: '完成',
                        height: 30,
                        kind: LButtonKind.quiet,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AutoMatchCard extends StatelessWidget {
  const _AutoMatchCard({
    required this.selected,
    required this.resolved,
    required this.onUse,
  });

  final bool selected;
  final SubtitleOptimizationProfile resolved;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    return _ProfileShell(
      selected: selected,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _ProfileIcon(icon: Icons.travel_explore_rounded),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Flexible(
                      child: Text(
                        '自动匹配场景（按文件名）',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    LTag(
                      label: '推荐',
                      color: LColors.accent,
                      dot: true,
                    ),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      const LTag(label: '当前使用', color: LColors.mint, dot: true),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  '按媒体文件名包含关键词自动选择私人配置；多个命中取 priority 最大者，未命中回退内置「默认清理」。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: LColors.muted2,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  resolved.builtin
                      ? '当前视频：未命中关键词 → 默认清理'
                      : '当前视频匹配：${resolved.name}（${resolved.id}）',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: LColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          selected
              ? const SizedBox(width: 80)
              : LButton(
                  label: '使用自动匹配',
                  height: 28,
                  kind: LButtonKind.quiet,
                  onTap: onUse,
                ),
        ],
      ),
    );
  }
}

class _BuiltinProfileCard extends StatelessWidget {
  const _BuiltinProfileCard({
    required this.profile,
    required this.selected,
    required this.onUse,
  });

  final SubtitleOptimizationProfile profile;
  final bool selected;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    return _ProfileShell(
      selected: selected,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _ProfileIcon(icon: Icons.cleaning_services_rounded),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    const LTag(label: '内置', color: LColors.muted),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      const LTag(label: '当前使用', color: LColors.mint, dot: true),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  profile.description,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: LColors.muted2,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  '内置基础清理始终启用，不需要 JSON 文件；私人配置在其上叠加自己的阶段规则。',
                  style: TextStyle(fontSize: 11, color: LColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          selected
              ? const SizedBox(width: 60)
              : LButton(
                  label: '使用',
                  height: 28,
                  kind: LButtonKind.quiet,
                  onTap: onUse,
                ),
        ],
      ),
    );
  }
}

class _PrivateProfileCard extends StatelessWidget {
  const _PrivateProfileCard({
    required this.profile,
    required this.selected,
    required this.busy,
    required this.onUse,
    required this.onExport,
    required this.onDelete,
  });

  final SubtitleOptimizationProfile profile;
  final bool selected;
  final bool busy;
  final VoidCallback onUse;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final keywords = profile.filenameKeywords;
    final ruleLine =
        '识别：清理 ${profile.stripPatterns.length} · 丢弃 ${profile.dropPatterns.length} · 噪音短语 ${profile.noisePhrases.length} · 原文替换 ${profile.sourceReplacements.length}'
        '　翻译：${profile.translationPromptSuffix.trim().isEmpty ? '无提示词' : '有提示词'} · 术语 ${profile.termRemaps.length}'
        '　译后：译文替换 ${profile.translationReplacements.length}';
    return _ProfileShell(
      selected: selected,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _ProfileIcon(icon: Icons.extension_rounded),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    const LTag(label: '私人', color: LColors.accent),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      const LTag(label: '当前使用', color: LColors.mint, dot: true),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${profile.id}${profile.description.isEmpty ? '' : ' · ${profile.description}'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: LColors.muted2,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  keywords.isEmpty
                      ? '文件名关键词：未设置（仅手动选择）'
                      : '文件名关键词：${keywords.join(' / ')} · 优先级 ${profile.priority}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: keywords.isEmpty ? LColors.muted : LColors.accent,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  ruleLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.8,
                    color: LColors.muted,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (selected)
                const LTag(label: '当前使用', color: LColors.mint, dot: true)
              else
                LButton(
                  label: '使用',
                  height: 28,
                  kind: LButtonKind.quiet,
                  onTap: busy ? null : onUse,
                ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                children: [
                  MiniIconButton(
                    icon: Icons.save_alt_rounded,
                    tooltip: '导出这个配置为 JSON…',
                    onTap: busy ? null : onExport,
                    size: 26,
                    iconSize: 14,
                  ),
                  MiniIconButton(
                    icon: Icons.delete_outline_rounded,
                    tooltip: '从配置目录删除这个 JSON',
                    onTap: busy ? null : onDelete,
                    size: 26,
                    iconSize: 14,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileShell extends StatelessWidget {
  const _ProfileShell({required this.selected, required this.child});

  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected
              ? LColors.accent.withValues(alpha: 0.35)
              : LColors.line,
        ),
      ),
      child: child,
    );
  }
}

class _ProfileIcon extends StatelessWidget {
  const _ProfileIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: LColors.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LColors.accent.withValues(alpha: 0.16)),
      ),
      child: Icon(icon, size: 17, color: LColors.accent),
    );
  }
}

/// In-app schema guide with copy / save-as-template actions (mirrors the
/// resolver rule guide dialog).
Future<void> showSubtitleProfileGuideDialog(
  BuildContext context,
  LumareelController controller,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _SubtitleProfileGuideDialog(controller: controller),
  );
}

class _SubtitleProfileGuideDialog extends StatefulWidget {
  const _SubtitleProfileGuideDialog({required this.controller});

  final LumareelController controller;

  @override
  State<_SubtitleProfileGuideDialog> createState() =>
      _SubtitleProfileGuideDialogState();
}

class _SubtitleProfileGuideDialogState
    extends State<_SubtitleProfileGuideDialog> {
  String? _message;
  bool _error = false;

  Future<void> _copyTemplate() async {
    await Clipboard.setData(
      const ClipboardData(text: subtitleProfileExampleTemplate),
    );
    if (mounted) {
      setState(() {
        _message = '已复制示例 JSON，可粘贴到配置文件后修改';
        _error = false;
      });
    }
  }

  Future<void> _saveTemplate() async {
    try {
      final location = await getSaveLocation(
        suggestedName: 'my-scene-profile.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: '字幕优化配置', extensions: ['json']),
        ],
        confirmButtonText: '保存示例配置',
      );
      if (location == null) return;
      var target = location.path;
      if (!target.toLowerCase().endsWith('.json')) target = '$target.json';
      await File(target).parent.create(recursive: true);
      await File(target).writeAsString(subtitleProfileExampleTemplate);
      if (mounted) {
        setState(() {
          _message = '已保存示例配置：$target（可在「字幕优化配置」导入）';
          _error = false;
        });
      }
    } catch (exception) {
      if (mounted) {
        setState(() {
          _message = '保存失败：$exception';
          _error = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = (MediaQuery.sizeOf(context).height - 80)
        .clamp(480.0, 720.0)
        .toDouble();
    return Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 720, maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.menu_book_rounded,
                    size: 18,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '字幕优化配置：说明与示例',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _GuideHeading('推荐结构：一个场景一个 JSON'),
                      const Text(
                        '多个场景（例如不同题材或专业领域）各建一个 JSON 文件；同一个场景的规则放在一个文件的 stages 里，不要按阶段拆成多个文件。旧版扁平字段（version 1）仍然兼容。',
                        style: TextStyle(
                          fontSize: 12,
                          color: LColors.muted,
                          height: 1.6,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const _GuideRow(
                        field: 'match.filenameKeywords / priority',
                        body: '自动匹配场景：媒体文件名（basename）小写包含任一关键词即命中；多个命中取 priority 最大者，未命中回退默认清理。',
                      ),
                      const _GuideRow(
                        field: 'stages.recognize',
                        body: '识别后 / 写原文前：stripPatterns（删文本）、dropPatterns（删整行）、noisePhrases（整行噪音短语）、sourceReplacements（原文正则替换）。',
                      ),
                      const _GuideRow(
                        field: 'stages.translate',
                        body: '翻译阶段：promptSuffix（追加到翻译提示词，保持紧凑）、glossary（原文触发术语表，同时用于提示词与译后校正）。',
                      ),
                      const _GuideRow(
                        field: 'stages.postTranslate',
                        body: '译文清洗后：translationReplacements（对译文做正则替换）。',
                      ),
                      const _GuideRow(
                        field: '规则写法',
                        body: 'stripPatterns / dropPatterns 为字符串数组；replacements 为 {pattern, replacement, caseSensitive?} 数组；glossary 为 {source, target, aliases?}。使用 Dart 正则，不执行代码。',
                      ),
                      const SizedBox(height: 8),
                      const _GuideHeading('示例 JSON（可直接复制修改）'),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111317),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: LColors.line),
                        ),
                        child: const SelectableText(
                          subtitleProfileExampleTemplate,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.5,
                            color: Color(0xFFC9D1D9),
                            fontFamily: 'Consolas',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '提示：glossary 的 source 命中采用 ASCII 整词 / 其他字符子串匹配；本地小模型对自由文本 promptSuffix 可能忽略或回显，自动生成的提示已压成紧凑格式，重要术语建议同时放进 glossary。',
                        style: TextStyle(
                          fontSize: 11,
                          color: LColors.muted2,
                          height: 1.5,
                        ),
                      ),
                      if (_message != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _message!,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: _error ? LColors.danger : LColors.mint,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  LButton(
                    label: '复制示例 JSON',
                    icon: Icons.copy_rounded,
                    height: 30,
                    kind: LButtonKind.primary,
                    onTap: _copyTemplate,
                  ),
                  LButton(
                    label: '保存示例为 JSON…',
                    icon: Icons.save_alt_rounded,
                    height: 30,
                    onTap: _saveTemplate,
                  ),
                  LButton(
                    label: '打开配置目录',
                    icon: Icons.folder_open_rounded,
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: widget.controller.openSubtitleProfileFolder,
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

class _GuideHeading extends StatelessWidget {
  const _GuideHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: LColors.accent,
        ),
      ),
    );
  }
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({required this.field, required this.body});

  final String field;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(
            fontSize: 11.5,
            color: LColors.muted,
            height: 1.55,
          ),
          children: [
            TextSpan(
              text: '$field  ',
              style: const TextStyle(
                color: LColors.text,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(text: body),
          ],
        ),
      ),
    );
  }
}
