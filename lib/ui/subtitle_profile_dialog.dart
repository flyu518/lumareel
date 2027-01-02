// ignore_for_file: deprecated_member_use, use_build_context_synchronously

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../services/subtitle_filter.dart';
import '../services/subtitle_profile_store.dart';
import '../theme.dart';
import 'ai_config_guides.dart';
import 'draggable_dialog.dart';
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
    builder: (dialogContext) =>
        _SubtitleProfileDialog(controller: controller, mediaPath: mediaPath),
  );
}

/// Opens the prompt editor for the current private profile, or creates a new
/// private prompt profile when the resolved profile is the built-in cleanup
/// (or a non-profile). Returns true when prompts were saved / created.
Future<bool> showSubtitlePromptEditorDialog(
  BuildContext context,
  LumareelController controller, {
  SubtitleOptimizationProfile? profile,
  String? mediaPath,
}) async {
  final resolved =
      profile ?? controller.subtitleProfileForPath(mediaPath ?? '');
  final stack = profile != null
      ? [profile]
      : controller.subtitleProfilesForPath(mediaPath ?? '');
  // Only edit a real, single private profile. A composite/built-in result
  // opens the create dialog instead of trying to save to a synthetic id.
  final target = stack.length == 1 && !resolved.builtin ? resolved : null;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _PromptEditDialog(controller: controller, profile: target),
  );
  return saved == true;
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
  final Set<String> _batchSelectedIds = <String>{};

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

  Future<void> _toggle(String id) async {
    if (_busy) return;
    await controller.toggleSubtitleProfile(id);
    if (mounted) setState(() {});
  }

  Future<void> _useDefaultOnly() async {
    if (_busy) return;
    await controller.setSubtitleProfiles([subtitleDefaultProfileId]);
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
      final next = <String>[
        ...controller.subtitleProfileIds.where((id) => id != importedId),
        importedId,
      ];
      await controller.setSubtitleProfiles(next);
      _showMessage('已导入并启用优化配置：$importedId（可在管理中与其他包叠加）');
    } catch (exception) {
      _showMessage('导入失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPastedProfile() async {
    if (_busy) return;
    var importedId = '';
    final imported = await showPastedJsonImportDialog(
      context,
      title: '粘贴 JSON 导入字幕优化配置',
      hint: '把外部 AI 返回的 JSON 粘贴到这里；也会校验 JSON、版本、字段、正则和重复 id。导入后自动启用。',
      confirmLabel: '校验并导入配置',
      onImport: (raw) async {
        importedId = await importSubtitleProfileJson(raw);
        return importedId;
      },
    );
    if (!mounted || !imported || importedId.isEmpty) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await controller.reloadSubtitleProfiles(announce: false);
      final next = <String>[
        ...controller.subtitleProfileIds.where((id) => id != importedId),
        importedId,
      ];
      await controller.setSubtitleProfiles(next);
      _showMessage('已粘贴导入并启用优化配置：$importedId（可在管理中与其他包叠加）');
      if (mounted) setState(() {});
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
      _batchSelectedIds.remove(profile.id);
      _showMessage('已删除优化配置：${profile.name}');
    } catch (exception) {
      _showMessage('删除失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editPrompts(SubtitleOptimizationProfile profile) async {
    if (_busy) return;
    final saved = await showSubtitlePromptEditorDialog(
      context,
      controller,
      profile: profile,
    );
    if (saved == true) {
      _showMessage('已保存「${profile.name}」的用户提示词');
    }
  }

  Future<void> _newPromptProfile() async {
    if (_busy) return;
    final saved = await showSubtitlePromptEditorDialog(context, controller);
    if (saved == true) {
      _showMessage('已创建并选用新的提示词配置');
    }
  }

  Future<void> _reload() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await controller.reloadSubtitleProfiles(announce: false);
      _pruneBatchSelection();
      _showMessage('已重新加载优化配置');
    } catch (exception) {
      _showMessage('重新加载失败：$exception', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> _selectedPrivateIds(List<SubtitleOptimizationProfile> profiles) {
    final ids = <String>[];
    for (final profile in profiles) {
      if (!profile.builtin && _batchSelectedIds.contains(profile.id)) {
        ids.add(profile.id);
      }
    }
    return ids;
  }

  void _pruneBatchSelection() {
    final valid = controller.subtitleProfiles
        .where((profile) => !profile.builtin)
        .map((profile) => profile.id)
        .toSet();
    _batchSelectedIds.removeWhere((id) => !valid.contains(id));
  }

  String _batchFailureSuffix(List<String> failures) {
    if (failures.isEmpty) return '';
    final more = failures.length > 1 ? ' 等' : '';
    return '，${failures.length} 个失败（${failures.first}$more）';
  }

  Future<void> _batchImport() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      List<XFile> files;
      try {
        files = await openFiles(
          acceptedTypeGroups: const [
            XTypeGroup(label: '字幕优化配置', extensions: ['json']),
          ],
          confirmButtonText: '批量导入优化配置',
        );
      } catch (exception) {
        _showMessage('无法打开文件选择器：$exception', error: true);
        return;
      }
      if (files.isEmpty) return;
      final imported = <String>[];
      final failures = <String>[];
      for (final file in files) {
        try {
          imported.add(await importSubtitleProfile(file.path));
        } catch (exception) {
          failures.add('${p.basename(file.path)}：${_errorText(exception)}');
        }
      }
      if (imported.isNotEmpty) {
        await controller.reloadSubtitleProfiles(announce: false);
        final next = <String>[
          ...controller.subtitleProfileIds.where(
            (id) => !imported.contains(id),
          ),
          ...imported,
        ];
        await controller.setSubtitleProfiles(next);
      }
      _showMessage(
        imported.isEmpty
            ? '批量导入失败：${failures.isEmpty ? '未导入任何配置' : failures.join('；')}'
            : '已批量导入并启用 ${imported.length} 个配置${_batchFailureSuffix(failures)}',
        error: imported.isEmpty,
      );
    } catch (exception) {
      _showMessage('批量导入失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _batchSetEnabled({required bool enabled}) async {
    if (_busy) return;
    final ids = _selectedPrivateIds(controller.subtitleProfiles);
    if (ids.isEmpty) return;
    setState(() => _busy = true);
    try {
      final next = batchUpdateEnabledSubtitleProfiles(
        controller.subtitleProfileIds,
        ids,
        enabled: enabled,
      );
      await controller.setSubtitleProfiles(next);
      final autoHint =
          !enabled &&
              controller.subtitleProfileIds.contains(subtitleProfileAutoId)
          ? '（自动匹配仍可能命中这些配置）'
          : '';
      _showMessage(
        enabled
            ? '已批量启用 ${ids.length} 个配置'
            : '已批量停用 ${ids.length} 个配置$autoHint',
      );
    } catch (exception) {
      _showMessage('批量更新启用状态失败：$exception', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _batchExport() async {
    if (_busy) return;
    final ids = _selectedPrivateIds(controller.subtitleProfiles);
    if (ids.isEmpty) return;
    setState(() => _busy = true);
    try {
      String? dirPath;
      try {
        dirPath = await getDirectoryPath(
          confirmButtonText: '选择备份目录（私有仓库请选 subtitle_profiles 子目录）',
        );
      } catch (exception) {
        _showMessage('无法打开文件夹选择器：$exception', error: true);
        return;
      }
      if (dirPath == null) return;
      final dir = Directory(dirPath);
      await dir.create(recursive: true);
      var ok = 0;
      final failures = <String>[];
      for (final id in ids) {
        try {
          final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
          await exportSubtitleProfile(id, p.join(dir.path, '$safeId.json'));
          ok++;
        } catch (exception) {
          failures.add('$id：${_errorText(exception)}');
        }
      }
      _showMessage(
        '已批量导出 $ok 个配置到 $dirPath${_batchFailureSuffix(failures)}',
        error: ok == 0,
      );
    } catch (exception) {
      _showMessage('批量导出失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _batchDelete() async {
    if (_busy) return;
    final ids = _selectedPrivateIds(controller.subtitleProfiles);
    if (ids.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LColors.panel,
        title: const Text('批量删除字幕优化配置', style: TextStyle(fontSize: 16)),
        content: Text(
          '将从配置目录删除所选 ${ids.length} 个配置的 JSON 文件。此操作不可撤销；仍处于启用列表的配置会自动移出，自动匹配未命中时回退默认清理。',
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
            label: '批量删除',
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
      var ok = 0;
      final failures = <String>[];
      for (final id in ids) {
        try {
          await removeSubtitleProfile(id);
          ok++;
          _batchSelectedIds.remove(id);
        } catch (exception) {
          failures.add('$id：${_errorText(exception)}');
        }
      }
      if (ok > 0) await controller.reloadSubtitleProfiles(announce: false);
      _showMessage(
        '已批量删除 $ok 个配置${_batchFailureSuffix(failures)}',
        error: ok == 0,
      );
    } catch (exception) {
      _showMessage('批量删除失败：${_errorText(exception)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = (MediaQuery.sizeOf(context).height - 72)
        .clamp(460.0, 760.0)
        .toDouble();
    return DraggableDialog(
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
            final resolvedProfiles = controller.subtitleProfilesForPath(
              mediaPath,
            );
            final diagnostics = controller.subtitleProfileDiagnosticsForPath(
              mediaPath,
            );
            final autoMatches = matchSubtitleProfilesByFilename(
              profiles,
              mediaPath,
            );
            final isAuto = controller.subtitleProfileIds.contains(
              subtitleProfileAutoId,
            );
            final defaultOnly =
                controller.subtitleProfileIds.length == 1 &&
                controller.subtitleProfileIds.first == subtitleDefaultProfileId;
            final resolvedNames = resolvedProfiles
                .map((profile) => profile.name)
                .join(' + ');
            final issues = controller.subtitleProfileIssues;
            final privateProfiles = profiles
                .where((profile) => !profile.builtin)
                .toList();
            final batchIds = _selectedPrivateIds(profiles);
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
                  const SizedBox(height: 4),
                  const LInfoDisclosure(
                    label: '说明',
                    text: '一个场景一个 JSON，文件内按识别 / 翻译 / 译后三阶段配置。可勾选多个包叠加：内置清理始终最先，自动匹配命中的包按 priority 降序叠加，手动启用的包按顺序追加；未命中回退默认清理。配置只包含正则、文本与提示词，不执行代码；提示词阶段由固定系统提示词保证行数 / 顺序 / 时间轴，并跟随当前翻译引擎。',
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    children: [
                      LButton(
                        key: const ValueKey('subtitle-profile-ai-guide'),
                        label: 'AI 配置说明',
                        icon: Icons.auto_awesome_rounded,
                        height: 30,
                        kind: LButtonKind.primary,
                        tooltip: '查看公开文档、复制发给外部 AI 的提示词、复制 / 保存 JSON 示例',
                        onTap: () => showSubtitleAiGuideDialog(context),
                      ),
                      LButton(
                        key: const ValueKey('subtitle-profile-paste-json'),
                        label: '粘贴 JSON 导入',
                        icon: Icons.content_paste_rounded,
                        height: 30,
                        tooltip: '把外部 AI 生成的 JSON 直接粘贴进来并校验',
                        onTap: _busy ? null : _importPastedProfile,
                      ),
                      LButton(
                        key: const ValueKey('subtitle-profile-new-prompts'),
                        label: '新建提示词配置',
                        icon: Icons.add_rounded,
                        height: 30,
                        tooltip: '不用手工写 JSON：填写用户提示词并创建一个可用的私人配置',
                        onTap: _busy ? null : _newPromptProfile,
                      ),
                      LButton(
                        key: const ValueKey('subtitle-profile-import'),
                        label: '导入配置…',
                        icon: Icons.file_open_rounded,
                        height: 30,
                        kind: LButtonKind.quiet,
                        onTap: _busy ? null : _importProfile,
                      ),
                      LButton(
                        key: const ValueKey('subtitle-profile-batch-import'),
                        label: '批量导入…',
                        icon: Icons.file_copy_rounded,
                        height: 30,
                        kind: LButtonKind.quiet,
                        tooltip: '一次选择多个 JSON 导入并启用；重复 id / 非法文件会跳过并汇总提示',
                        onTap: _busy ? null : _batchImport,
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
                        onTap: () =>
                            showSubtitleProfileGuideDialog(context, controller),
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
                          color:
                              (_messageIsError ? LColors.danger : LColors.mint)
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
                            resolvedProfiles.isEmpty
                                ? (isAuto
                                      ? '已启用：自动匹配（未命中关键词 → 仅默认清理）'
                                      : '已启用：仅默认清理')
                                : '已启用：$resolvedNames'
                                      '${resolvedProfiles.length > 1 ? '（${resolvedProfiles.length} 个包叠加）' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: LColors.text,
                            ),
                          ),
                        ),
                        Text(
                          resolvedProfiles.isEmpty
                              ? '默认清理'
                              : '${resolvedProfiles.length} 个包${isAuto ? ' + 自动匹配' : ''}',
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
                  if (diagnostics.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Tooltip(
                      message: diagnostics.join('\n'),
                      child: Text(
                        '叠加提示（${diagnostics.length}）：${diagnostics.first}'
                        '${diagnostics.length > 1 ? '（另有 ${diagnostics.length - 1} 条）' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: LColors.amber,
                        ),
                      ),
                    ),
                  ],
                  if (privateProfiles.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                      decoration: BoxDecoration(
                        color: LColors.panelSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: LColors.line),
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            '批量操作',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: LColors.muted,
                            ),
                          ),
                          Text(
                            '已选 ${batchIds.length}/${privateProfiles.length}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          LButton(
                            key: const ValueKey('profile-batch-select-all'),
                            label: '全选',
                            height: 26,
                            kind: LButtonKind.quiet,
                            onTap: _busy
                                ? null
                                : () => setState(() {
                                    _batchSelectedIds
                                      ..clear()
                                      ..addAll(
                                        privateProfiles.map(
                                          (profile) => profile.id,
                                        ),
                                      );
                                  }),
                          ),
                          LButton(
                            key: const ValueKey('profile-batch-clear'),
                            label: '清除选择',
                            height: 26,
                            kind: LButtonKind.quiet,
                            onTap: _busy || batchIds.isEmpty
                                ? null
                                : () => setState(_batchSelectedIds.clear),
                          ),
                          LButton(
                            key: const ValueKey('profile-batch-enable'),
                            label: '批量启用',
                            height: 26,
                            kind: LButtonKind.quiet,
                            tooltip: '把所选私人配置加入启用列表；不改变全局默认范围',
                            onTap: _busy || batchIds.isEmpty
                                ? null
                                : () => _batchSetEnabled(enabled: true),
                          ),
                          LButton(
                            key: const ValueKey('profile-batch-disable'),
                            label: '批量停用',
                            height: 26,
                            kind: LButtonKind.quiet,
                            tooltip: '把所选私人配置从启用列表移除；自动匹配仍按关键词生效',
                            onTap: _busy || batchIds.isEmpty
                                ? null
                                : () => _batchSetEnabled(enabled: false),
                          ),
                          LButton(
                            key: const ValueKey('profile-batch-export'),
                            label: '批量导出…',
                            height: 26,
                            kind: LButtonKind.quiet,
                            tooltip: '把所选配置原样导出到指定文件夹（可用于备份 / 私有仓库）',
                            onTap: _busy || batchIds.isEmpty
                                ? null
                                : _batchExport,
                          ),
                          LButton(
                            key: const ValueKey('profile-batch-delete'),
                            label: '批量删除…',
                            height: 26,
                            kind: LButtonKind.quiet,
                            tooltip: '删除所选私人配置的 JSON 文件（需确认，不可撤销）',
                            onTap: _busy || batchIds.isEmpty
                                ? null
                                : _batchDelete,
                          ),
                        ],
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
                          autoMatches: autoMatches,
                          onUse: () => _toggle(subtitleProfileAutoId),
                        ),
                        const SizedBox(height: 8),
                        for (final profile in profiles) ...[
                          if (profile.builtin)
                            _BuiltinProfileCard(
                              profile: profile,
                              selected: defaultOnly,
                              onUse: _useDefaultOnly,
                            )
                          else
                            _PrivateProfileCard(
                              profile: profile,
                              selected: controller.subtitleProfileIds.contains(
                                profile.id,
                              ),
                              busy: _busy,
                              batchSelected: _batchSelectedIds.contains(
                                profile.id,
                              ),
                              onUse: () => _toggle(profile.id),
                              onExport: () => _exportProfile(profile),
                              onDelete: () => _deleteProfile(profile),
                              onEditPrompts: () => _editPrompts(profile),
                              onToggleBatch: () => setState(() {
                                if (!_batchSelectedIds.add(profile.id)) {
                                  _batchSelectedIds.remove(profile.id);
                                }
                              }),
                            ),
                          const SizedBox(height: 8),
                        ],
                        if (!profiles.any((profile) => !profile.builtin))
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              '还没有私人配置。点上方「新建提示词配置」即可直接填写翻译附加要求、识别后校对与译后润色提示词；也可以导入 JSON 或打开配置目录放置文件，或点「说明与示例」查看字段与模板。',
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
                        child: LInfoDisclosure(
                          label: '说明',
                          text: '可同时启用多个包叠加；自动匹配按文件名（不含目录）小写包含关键词，命中多个时按 priority 降序全部叠加，同优先级按配置文件名排序。修改 JSON 后点刷新。私人配置只在本机，建议定期「全选 → 批量导出…」备份到私有 GitHub 仓库的 subtitle_profiles 子目录或其它安全目录。',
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
    required this.autoMatches,
    required this.onUse,
  });

  final bool selected;
  final List<SubtitleOptimizationProfile> autoMatches;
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
                    LTag(label: '推荐', color: LColors.accent, dot: true),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      const LTag(label: '已启用', color: LColors.mint, dot: true),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                const LInfoDisclosure(
                  label: '说明',
                  text: '按媒体文件名关键词自动选择私人配置；命中多个时按 priority 降序全部叠加，未命中回退内置「默认清理」。可与其他包叠加。',
                ),
                const SizedBox(height: 2),
                Text(
                  autoMatches.isEmpty
                      ? '当前视频：未命中关键词 → 默认清理'
                      : '当前视频匹配：${autoMatches.map((profile) => profile.name).join(' + ')}',
                  style: const TextStyle(fontSize: 11.5, color: LColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          LButton(
            label: selected ? '取消启用' : '启用',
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
                      const LTag(
                        label: '仅默认清理',
                        color: LColors.mint,
                        dot: true,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                LInfoDisclosure(label: '说明', text: profile.description),
                const SizedBox(height: 2),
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
                  label: '仅用默认清理',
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
    required this.batchSelected,
    required this.onUse,
    required this.onExport,
    required this.onDelete,
    required this.onEditPrompts,
    required this.onToggleBatch,
  });

  final SubtitleOptimizationProfile profile;
  final bool selected;
  final bool busy;
  final bool batchSelected;
  final VoidCallback onUse;
  final VoidCallback onExport;
  final VoidCallback onDelete;
  final VoidCallback onEditPrompts;
  final VoidCallback onToggleBatch;

  @override
  Widget build(BuildContext context) {
    final keywords = profile.filenameKeywords;
    final ruleLine =
        '识别：清理 ${profile.stripPatterns.length} · 丢弃 ${profile.dropPatterns.length} · 噪音短语 ${profile.noisePhrases.length} · 原文替换 ${profile.sourceReplacements.length} · 校对 ${profile.recognizeUserPrompt.trim().isEmpty ? '无' : '有提示词'}'
        '　翻译：${profile.translationPromptSuffix.trim().isEmpty ? '无提示词' : '有提示词'} · 术语 ${profile.termRemaps.length}'
        '　译后：译文替换 ${profile.translationReplacements.length} · 润色 ${profile.postTranslateUserPrompt.trim().isEmpty ? '无' : '有提示词'}';
    return _ProfileShell(
      selected: selected,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message: batchSelected ? '取消批量选择' : '选择用于批量启用 / 停用 / 导出 / 删除',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: busy ? null : onToggleBatch,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 2, 4, 2),
                child: Icon(
                  batchSelected
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 18,
                  color: batchSelected ? LColors.accent : LColors.muted2,
                ),
              ),
            ),
          ),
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
                      const LTag(label: '已启用', color: LColors.mint, dot: true),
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
                const SizedBox(height: 1),
                LInfoDisclosure(label: '规则详情', text: ruleLine),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              LButton(
                label: selected ? '取消启用' : '启用',
                height: 28,
                kind: LButtonKind.quiet,
                onTap: busy ? null : onUse,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                children: [
                  MiniIconButton(
                    icon: Icons.edit_note_rounded,
                    tooltip: '编辑翻译附加要求 / 识别后校对 / 译后润色的提示词…',
                    onTap: busy ? null : onEditPrompts,
                    size: 26,
                    iconSize: 15,
                  ),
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
    builder: (dialogContext) =>
        _SubtitleProfileGuideDialog(controller: controller),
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
    return DraggableDialog(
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
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 5),
                  LButton(
                    label: 'AI 配置说明',
                    icon: Icons.auto_awesome_rounded,
                    height: 30,
                    onTap: () => showSubtitleAiGuideDialog(context),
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
                        body: '自动匹配场景：媒体文件名（basename）小写包含任一关键词即命中；命中多个时按 priority 降序全部叠加，未命中回退默认清理。',
                      ),
                      const _GuideRow(
                        field: 'stages.recognize',
                        body: '识别后 / 写原文前：stripPatterns（删文本）、dropPatterns（删整行）、noisePhrases（整行噪音短语）、sourceReplacements（原文正则替换），以及可选的 userPrompt（识别后校对用户提示词）。',
                      ),
                      const _GuideRow(
                        field: 'stages.translate',
                        body: '翻译阶段：promptSuffix（自定义翻译附加要求，追加到固定翻译系统提示词；可在卡片上的「编辑提示词」中修改）、glossary（原文触发术语表，同时用于提示词与译后校正）。',
                      ),
                      const _GuideRow(
                        field: 'stages.postTranslate',
                        body: '译文清洗后：translationReplacements（对译文做正则替换），以及可选的 userPrompt（译后润色用户提示词）。',
                      ),
                      const _GuideRow(
                        field: '固定系统提示词 + 自定义用户提示词',
                        body: '识别后校对与译后润色由应用固定系统提示词强制限制：必须返回与输入等长同序的 JSON 字符串数组，不合并 / 拆分 / 丢弃行、不改时间轴、不解释；译后润色还会强制保持目标语言并对照原文修正。私人配置里的 userPrompt 只放到用户消息中，负责场景、语气、术语与修改重点，不能覆盖系统硬规则。留空即不启用该阶段。',
                      ),
                      const _GuideRow(
                        field: '提示词怎么写更有效',
                        body: '写清场景、受众、语气、术语和「不要做什么」，尽量短而具体，避免与系统规则冲突。例如：「这是悬疑剧的紧张对白：译文要口语、简短、保留悬念；不要解释剧情，不要堆砌语气词；人名按术语表。」建议先用一两条短视频对比，再逐步调整；重要术语仍建议用 glossary / 替换规则兜底。',
                      ),
                      const _GuideRow(
                        field: '提示词阶段何时运行',
                        body: '跟随当前翻译引擎（本地 llama-server 或云端 API）；仅需要翻译的任务会运行提示词阶段，云端会额外计费。识别后校对只在重新识别时运行，复用已识别原文不会重新校对；仅识别原文任务不运行提示词阶段。模型输出不合格 / 失败时，对应行会保留优化前文本并在任务完成提示中说明回退。不用手写 JSON：字幕工坊优化配置行点「编辑提示词」，或在管理优化配置点「新建提示词配置」。',
                      ),
                      const _GuideRow(
                        field: '多包叠加与冲突',
                        body: '可同时启用多个包：内置清理始终最先；自动匹配命中的包按 priority 降序叠加（同优先级按文件名顺序），手动启用的包再按顺序追加。strip / drop / replacements 按启用顺序执行，noisePhrases 合并；glossary 合并，同一源词冲突时后启用的包生效（旧目标会并入 aliases，并在顶部显示叠加提示）；prompt 会带【包名】合并且相同文本去重。冲突请直接修改对应包 JSON。',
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
                        '提示：glossary 的 source 命中采用 ASCII 整词 / 其他字符子串匹配；本地 4B 小模型对自由文本提示可能忽略、回显或输出不合格式，系统提示词与校验能兜底格式，但风格效果仍取决于模型能力；云端 / 更强的通用模型通常更擅长遵循提示词。重要术语建议同时放进 glossary。',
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

class _PromptEditDialog extends StatefulWidget {
  const _PromptEditDialog({required this.controller, this.profile});

  final LumareelController controller;
  final SubtitleOptimizationProfile? profile;

  @override
  State<_PromptEditDialog> createState() => _PromptEditDialogState();
}

class _PromptEditDialogState extends State<_PromptEditDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _keywordsController;
  late final TextEditingController _translationPromptController;
  late final TextEditingController _recognizeController;
  late final TextEditingController _postTranslateController;
  bool _saving = false;
  String? _error;

  bool get _creating => widget.profile == null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.profile?.name ?? '我的提示词配置',
    );
    _keywordsController = TextEditingController(
      text: widget.profile?.filenameKeywords.join(', ') ?? '',
    );
    _translationPromptController = TextEditingController(
      text: widget.profile?.translationPromptSuffix ?? '',
    );
    _recognizeController = TextEditingController(
      text: widget.profile?.recognizeUserPrompt ?? '',
    );
    _postTranslateController = TextEditingController(
      text: widget.profile?.postTranslateUserPrompt ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _keywordsController.dispose();
    _translationPromptController.dispose();
    _recognizeController.dispose();
    _postTranslateController.dispose();
    super.dispose();
  }

  InputDecoration _decoration(String label, String hint) => InputDecoration(
    labelText: label,
    hintText: hint,
    alignLabelWithHint: true,
    hintStyle: const TextStyle(fontSize: 11.5, color: LColors.muted2),
    labelStyle: const TextStyle(fontSize: 12.5, color: LColors.muted),
    filled: true,
    fillColor: LColors.panelSoft,
    contentPadding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: LColors.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: LColors.accent),
    ),
  );

  Future<void> _save() async {
    if (_saving) return;
    final translationPrompt = _translationPromptController.text.trim();
    final recognizePrompt = _recognizeController.text.trim();
    final postTranslatePrompt = _postTranslateController.text.trim();
    if (_creating &&
        translationPrompt.isEmpty &&
        recognizePrompt.isEmpty &&
        postTranslatePrompt.isEmpty) {
      setState(() {
        _error = '请至少填写一个提示词（翻译附加要求、识别后校对或译后润色）。';
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_creating) {
        final keywords = _keywordsController.text
            .split(RegExp(r'[,，、;；]'))
            .map((keyword) => keyword.trim())
            .where((keyword) => keyword.isNotEmpty)
            .toList();
        await widget.controller.createSubtitleProfileForPrompts(
          name: _nameController.text,
          filenameKeywords: keywords,
          translationPromptSuffix: translationPrompt,
          recognizeUserPrompt: recognizePrompt,
          postTranslateUserPrompt: postTranslatePrompt,
        );
      } else {
        await widget.controller.updateSubtitleProfilePrompts(
          widget.profile!.id,
          recognizeUserPrompt: recognizePrompt,
          postTranslateUserPrompt: postTranslatePrompt,
          translationPromptSuffix: translationPrompt,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = exception.toString().replaceFirst(
            'SubtitleProfileException: ',
            '',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableDialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 660,
          maxHeight: (MediaQuery.sizeOf(context).height - 80)
              .clamp(420.0, 820.0)
              .toDouble(),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.edit_note_rounded,
                    size: 19,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _creating
                          ? '新建提示词配置'
                          : '编辑提示词 · ${widget.profile?.name ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    onTap: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_creating) ...[
                        TextField(
                          controller: _nameController,
                          enabled: !_saving,
                          style: const TextStyle(fontSize: 12.5),
                          decoration: _decoration('配置名称', '例如：我的提示词配置'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _keywordsController,
                          enabled: !_saving,
                          style: const TextStyle(fontSize: 12.5),
                          decoration: _decoration(
                            '文件名关键词（可选，用于自动匹配场景）',
                            '例如：纪录片, 访谈；留空则仅手动选择。',
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      const LInfoDisclosure(
                        label: '说明',
                        text: '系统提示词由应用固定。翻译阶段固定要求逐行翻译并返回等长同序 JSON 数组；识别后校对与译后润色固定要求不合并 / 拆分 / 丢弃行、不改时间轴、不输出解释，译后润色还必须保持目标语言并对照原文修正。这里只填写场景化的自定义提示词；校对 / 润色留空则关闭对应阶段。',
                      ),
                      const SizedBox(height: 11),
                      TextField(
                        controller: _translationPromptController,
                        enabled: !_saving,
                        minLines: 2,
                        maxLines: 3,
                        style: const TextStyle(fontSize: 12.5, height: 1.5),
                        decoration: _decoration(
                          '翻译阶段 · 附加翻译要求（可选）',
                          '例如：使用自然、口语化的字幕语气；保持原文的幽默感与节奏。',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _recognizeController,
                        enabled: !_saving,
                        minLines: 2,
                        maxLines: 4,
                        style: const TextStyle(fontSize: 12.5, height: 1.5),
                        decoration: _decoration(
                          '识别后校对 · 用户提示词（可选）',
                          '例如：修正同音错词与标点，统一人名写法；不要改变语气。',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _postTranslateController,
                        enabled: !_saving,
                        minLines: 3,
                        maxLines: 5,
                        style: const TextStyle(fontSize: 12.5, height: 1.5),
                        decoration: _decoration(
                          '译后润色 · 用户提示词（可选）',
                          '例如：这是悬疑剧的紧张对白：译文要口语、简短、保留悬念；不要解释剧情，不要堆砌语气词。',
                        ),
                      ),
                      const SizedBox(height: 8),
                      const LInfoDisclosure(
                        label: '说明',
                        text: '提示词阶段跟随当前翻译引擎；云端会额外计费。只改清晰错误、保持意思不变；模型输出不合格时对应行会保留优化前文本，并在任务完成提示中说明回退。',
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 7),
                        Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: LColors.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 11),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  LButton(
                    label: '取消',
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 7),
                  LButton(
                    key: const ValueKey('save-subtitle-prompts'),
                    label: _saving ? '保存中…' : (_creating ? '保存并启用' : '保存提示词'),
                    icon: Icons.save_rounded,
                    height: 30,
                    kind: LButtonKind.primary,
                    onTap: _saving ? null : _save,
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
