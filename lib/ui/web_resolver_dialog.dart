// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../services/web_playback_resolver.dart';
import '../theme.dart';
import 'ai_config_guides.dart';
import 'dialogs.dart';
import 'resolver_guide_dialog.dart';
import 'widgets.dart';

/// Settings → 网页播放解析: list built-in providers and JSON rule packs, toggle
/// them, change priority, import/remove rule packs, open the rule directory and
/// test a URL against the current providers.
Future<void> showWebResolverDialog(
  BuildContext context,
  LumareelController controller,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 760),
        child: SizedBox(
          width: 900,
          height: 740,
          child: _WebResolverDialog(
            controller: controller,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _WebResolverDialog extends StatefulWidget {
  const _WebResolverDialog({required this.controller, required this.onClose});

  final LumareelController controller;
  final VoidCallback onClose;

  @override
  State<_WebResolverDialog> createState() => _WebResolverDialogState();
}

class _WebResolverDialogState extends State<_WebResolverDialog> {
  WebPlaybackProviderCatalog? _catalog;
  bool _loading = true;
  bool _busy = false;
  bool _testing = false;
  String? _message;
  bool _messageIsError = false;
  String? _testResult;
  final TextEditingController _testController = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_reload(force: false));
  }

  @override
  void dispose() {
    _testController.dispose();
    super.dispose();
  }

  void _showMessage(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  Future<void> _reload({bool force = true}) async {
    if (mounted) {
      setState(() {
        _loading = _catalog == null;
        _busy = true;
      });
    }
    try {
      final catalog = await WebPlaybackResolver.loadCatalog(reload: force);
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _loading = false;
      });
    } catch (exception) {
      _showMessage('加载解析提供方失败：$exception', error: true);
      if (mounted) setState(() => _loading = false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply(
    Future<WebPlaybackProviderCatalog> Function() action, {
    String? successMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final catalog = await action();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _message = successMessage;
        _messageIsError = false;
      });
    } catch (exception) {
      _showMessage(
        exception.toString().replaceFirst('WebPlaybackException: ', ''),
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(WebPlaybackProviderInfo entry, bool value) async {
    await _apply(
      () => WebPlaybackResolver.setProviderEnabled(entry.id, value),
      successMessage: '${value ? '已启用' : '已停用'}：${entry.name}',
    );
  }

  Future<void> _bumpPriority(WebPlaybackProviderInfo entry, int delta) async {
    await _apply(
      () => WebPlaybackResolver.setProviderPriority(
        entry.id,
        entry.priority + delta,
      ),
      successMessage:
          '已调整优先级：${entry.name} → ${(entry.priority + delta).clamp(1, 999)}',
    );
  }

  Future<void> _importRulePack() async {
    if (_busy) return;
    XFile? file;
    try {
      file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: '网页解析规则包', extensions: ['json']),
        ],
        confirmButtonText: '导入规则包',
      );
    } catch (exception) {
      _showMessage('无法打开文件选择器：$exception', error: true);
      return;
    }
    if (file == null) return;
    final name = p.basename(file.path);
    await _apply(
      () => WebPlaybackResolver.importRulePack(file!.path),
      successMessage: '已导入规则包：$name',
    );
  }

  Future<void> _importPastedRulePack() async {
    if (_busy) return;
    final imported = await showPastedJsonImportDialog(
      context,
      title: '粘贴 JSON 导入网页规则',
      hint: '把外部 AI 返回的 JSON 或代码块粘贴到这里；也会校验 JSON、匹配条件、正则和重复 id。',
      confirmLabel: '校验并导入规则',
      onImport: (raw) async {
        await WebPlaybackResolver.importRuleJson(raw);
        return '已导入网页规则';
      },
    );
    if (!mounted || !imported) return;
    await _reload(force: true);
    _showMessage('已粘贴导入网页规则；可在下方「自定义规则包」中查看。');
  }

  Future<void> _removeRulePack(WebPlaybackProviderInfo entry) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LColors.panel,
        title: const Text('删除规则包', style: TextStyle(fontSize: 16)),
        content: Text(
          '将从 ${_catalog?.directoryPath ?? '规则目录'} 删除「${entry.name}」的规则文件（${entry.id}.json）。此操作不可撤销。',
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
    await _apply(
      () => WebPlaybackResolver.removeRulePack(entry.id),
      successMessage: '已删除规则包：${entry.name}',
    );
  }

  Future<void> _exportRulePack(WebPlaybackProviderInfo entry) async {
    final location = await getSaveLocation(
      suggestedName: '${entry.id}.json',
      acceptedTypeGroups: const [
        XTypeGroup(label: '网页解析规则包', extensions: ['json']),
      ],
      confirmButtonText: '导出规则包',
    );
    if (location == null) return;
    var target = location.path;
    if (!target.toLowerCase().endsWith('.json')) target = '$target.json';
    try {
      final saved = await WebPlaybackResolver.exportRulePack(entry.id, target);
      _showMessage('已导出规则包：$saved');
    } catch (exception) {
      _showMessage(
        '导出失败：${exception.toString().replaceFirst('WebPlaybackException: ', '')}',
        error: true,
      );
    }
  }

  Future<void> _openDirectory() async {
    final catalog = _catalog;
    if (catalog == null) return;
    try {
      final directory = Directory(catalog.directoryPath);
      if (!await directory.exists()) await directory.create(recursive: true);
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [directory.path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [directory.path]);
      } else {
        await Process.start('xdg-open', [directory.path]);
      }
    } catch (exception) {
      _showMessage('无法打开规则目录：$exception', error: true);
    }
  }

  Future<void> _testUrl() async {
    if (_testing) return;
    final raw = _testController.text.trim();
    if (raw.isEmpty) {
      setState(() => _testResult = '请先在设置里填入一个 http/https 网页地址');
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final source = await WebPlaybackResolver.resolve(raw);
      if (!mounted) return;
      if (source == null) {
        setState(() => _testResult = '未命中任何启用的网页解析提供方（会回退到 yt-dlp 或提示不支持）。');
      } else {
        final uri = Uri.tryParse(source.streamUrl);
        final hls = source.streamUrl.toLowerCase().contains('.m3u8');
        setState(() {
          _testResult =
              '命中提供方：${source.providerName ?? source.providerId ?? '未知'}\n'
              '标题：${source.title}\n'
              '视频流：${uri?.host ?? '未知主机'} · ${hls ? 'HLS' : '直链'} · 第 ${source.episode} 集';
        });
      }
    } catch (exception) {
      if (mounted) {
        setState(
          () => _testResult =
              '解析失败：${exception.toString().replaceFirst('WebPlaybackException: ', '')}',
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final builtIns =
        catalog?.entries.where((entry) => entry.builtIn).toList() ?? [];
    final rules =
        catalog?.entries.where((entry) => !entry.builtIn).toList() ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.extension_outlined,
                size: 20,
                color: LColors.accent,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '网页播放解析',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const LInfoDisclosure(
                      label: '说明',
                      text: 'yt-dlp 无法识别时，会按优先级依次尝试已启用的提供方。内置提供方处理现有两类模板；自定义规则包只做声明式匹配与提取，不执行任何代码。',
                    ),
                  ],
                ),
              ),
              MiniIconButton(
                icon: Icons.close_rounded,
                tooltip: '关闭',
                size: 30,
                iconSize: 17,
                onTap: widget.onClose,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                catalog == null
                    ? '规则目录读取中…'
                    : '规则目录：${_displayResolverDirectory(catalog.directoryPath)}',
                style: const TextStyle(fontSize: 11, color: LColors.muted2),
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  LButton(
                    key: const ValueKey('resolver-ai-guide'),
                    label: 'AI 配置说明',
                    icon: Icons.auto_awesome_rounded,
                    height: 30,
                    kind: LButtonKind.primary,
                    onTap: () => showResolverAiGuideDialog(context),
                  ),
                  LButton(
                    key: const ValueKey('resolver-paste-json'),
                    label: '粘贴 JSON 导入',
                    icon: Icons.content_paste_rounded,
                    height: 30,
                    onTap: _busy ? null : _importPastedRulePack,
                  ),
                  LButton(
                    label: '导入规则包',
                    icon: Icons.file_upload_outlined,
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: _busy ? null : _importRulePack,
                  ),
                  LButton(
                    label: '说明与示例',
                    icon: Icons.menu_book_outlined,
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: () => showResolverGuideDialog(context),
                  ),
                  LButton(
                    label: '打开目录',
                    icon: Icons.folder_open_rounded,
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: _openDirectory,
                  ),
                  LButton(
                    label: '重新加载',
                    icon: Icons.refresh_rounded,
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: _busy ? null : () => _reload(force: true),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
            child: Text(
              _message!,
              style: TextStyle(
                fontSize: 11.5,
                color: _messageIsError ? LColors.danger : LColors.mint,
                height: 1.4,
              ),
            ),
          ),
        const Divider(height: 1, color: LColors.line),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: LColors.accent,
                  ),
                )
              : catalog == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        '规则目录加载失败',
                        style: TextStyle(fontSize: 13, color: LColors.muted),
                      ),
                      const SizedBox(height: 8),
                      LButton(
                        label: '重试',
                        icon: Icons.refresh_rounded,
                        onTap: () => _reload(force: true),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '内置提供方',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: LColors.muted2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final entry in builtIns) _providerRow(entry),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Text(
                            '自定义规则包',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.1,
                              color: LColors.muted2,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '${rules.length} 个',
                            style: const TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (rules.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: LColors.panelSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: LColors.line),
                          ),
                          child: const Text(
                            '还没有自定义规则包。点上方「说明与示例」查看写法与可复制模板；也可以把 JSON 规则文件放进规则目录，或点「导入规则包」。',
                            style: TextStyle(
                              fontSize: 12,
                              color: LColors.muted,
                              height: 1.5,
                            ),
                          ),
                        )
                      else
                        for (final entry in rules) _providerRow(entry),
                      if (catalog.issues.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text(
                          '加载有问题的规则文件',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: LColors.danger,
                          ),
                        ),
                        const SizedBox(height: 5),
                        for (final issue in catalog.issues)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '${issue.file}：${issue.message}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: LColors.danger,
                                height: 1.4,
                              ),
                            ),
                          ),
                      ],
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: LColors.line),
                      const SizedBox(height: 12),
                      const Text(
                        '测试 URL',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: LColors.muted2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _testController,
                              style: const TextStyle(fontSize: 12.5),
                              decoration: lInputDecoration(
                                '粘贴一个网页地址，只测试网页解析提供方，不落库、不下载',
                                label: '网页地址',
                              ),
                              onSubmitted: (_) => _testUrl(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          LButton(
                            label: _testing ? '解析中…' : '测试',
                            icon: Icons.science_outlined,
                            height: 34,
                            onTap: _testing ? null : _testUrl,
                          ),
                        ],
                      ),
                      if (_testResult != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: LColors.panelSoft,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: LColors.line),
                          ),
                          child: SelectableText(
                            _testResult!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: LColors.muted,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _providerRow(WebPlaybackProviderInfo entry) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        decoration: BoxDecoration(
          color: LColors.panelSoft,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: LColors.line),
        ),
        child: Row(
          children: [
            Icon(
              entry.builtIn ? Icons.widgets_outlined : Icons.extension_outlined,
              size: 18,
              color: entry.enabled ? LColors.accent : LColors.muted2,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          entry.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: entry.enabled
                                ? LColors.text
                                : LColors.muted2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      LTag(
                        label: entry.builtIn ? '内置' : '规则包',
                        color: entry.builtIn ? LColors.blue : LColors.mint,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.id} · v${entry.version}${entry.filePath == null ? '' : ' · ${p.basename(entry.filePath!)}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: LColors.muted2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '优先级 ${entry.priority}',
              style: const TextStyle(fontSize: 11, color: LColors.muted),
            ),
            MiniIconButton(
              icon: Icons.keyboard_arrow_up_rounded,
              tooltip: '提高优先级',
              size: 26,
              iconSize: 18,
              onTap: _busy || entry.priority >= 999
                  ? null
                  : () => _bumpPriority(entry, 5),
            ),
            MiniIconButton(
              icon: Icons.keyboard_arrow_down_rounded,
              tooltip: '降低优先级',
              size: 26,
              iconSize: 18,
              onTap: _busy || entry.priority <= 1
                  ? null
                  : () => _bumpPriority(entry, -5),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: entry.enabled ? '已启用（点击停用）' : '已停用（点击启用）',
              child: Switch.adaptive(
                value: entry.enabled,
                onChanged: _busy ? null : (value) => _toggle(entry, value),
              ),
            ),
            if (!entry.builtIn)
              MiniIconButton(
                icon: Icons.file_download_outlined,
                tooltip: '导出规则包…',
                size: 28,
                iconSize: 16,
                onTap: _busy ? null : () => _exportRulePack(entry),
              ),
            if (!entry.builtIn)
              MiniIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: '删除规则包',
                size: 28,
                iconSize: 16,
                color: LColors.danger,
                onTap: _busy ? null : () => _removeRulePack(entry),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shows the default Windows resolver directory as `%APPDATA%\...` instead of
/// exposing the full user profile path in the settings dialog.
String _displayResolverDirectory(String directoryPath) {
  if (!Platform.isWindows) return directoryPath;
  final appData = (Platform.environment['APPDATA'] ?? '').trim();
  if (appData.isEmpty) return directoryPath;
  final defaultDir = p.join(appData, 'com.lumareel', 'lumareel', 'resolvers');
  if (p.normalize(directoryPath).toLowerCase() ==
      p.normalize(defaultDir).toLowerCase()) {
    return r'%APPDATA%\com.lumareel\lumareel\resolvers';
  }
  return directoryPath;
}
