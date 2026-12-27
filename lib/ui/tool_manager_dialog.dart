// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../services/tool_manager.dart';
import '../theme.dart';
import 'widgets.dart';

Future<void> showToolsManagerDialog(
  BuildContext context,
  LumareelController controller,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _ToolManagerDialog(controller: controller),
  );
}

class _ToolSpec {
  const _ToolSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
  });

  final String id;
  final String name;
  final String description;
  final IconData icon;
}

const List<_ToolSpec> _toolSpecs = [
  _ToolSpec(
    id: 'ytDlp',
    name: 'yt-dlp',
    description: '链接解析与下载（视频 / 音频）',
    icon: Icons.download_rounded,
  ),
  _ToolSpec(
    id: 'ffmpeg',
    name: 'ffmpeg + ffprobe',
    description: '抽音、截图、悬停帧预览、字幕烧录与录制片段（下载约 100 MB）',
    icon: Icons.movie_filter_outlined,
  ),
  _ToolSpec(
    id: 'whisperModel',
    name: 'Whisper tiny 模型',
    description: '本地语音识别模型 ggml-tiny.bin（约 74 MB，通过 hf-mirror 下载）',
    icon: Icons.memory_rounded,
  ),
  _ToolSpec(
    id: 'whisperCli',
    name: 'Whisper 本地运行时',
    description: 'whisper-cli.exe + whisper.dll + ggml*.dll；需从 whisper.cpp 构建或手动放入 tools/',
    icon: Icons.graphic_eq_rounded,
  ),
];

class _ToolManagerDialog extends StatefulWidget {
  const _ToolManagerDialog({required this.controller});

  final LumareelController controller;

  @override
  State<_ToolManagerDialog> createState() => _ToolManagerDialogState();
}

class _ToolManagerDialogState extends State<_ToolManagerDialog> {
  final Map<String, ToolSnapshot> _snapshots = {};
  bool _loading = true;

  LumareelController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.clearToolJobResult();
    _refresh();
  }

  Future<void> _refresh() async {
    final entries = await Future.wait(
      ToolManager.managedIds.map(
        (id) async => MapEntry(id, await ToolManager.snapshot(id)),
      ),
    );
    if (!mounted) return;
    setState(() {
      _snapshots
        ..clear()
        ..addAll(Map.fromEntries(entries));
      _loading = false;
    });
  }

  Future<void> _install(String id) async {
    await c.installTool(id);
    if (mounted) await _refresh();
  }

  Future<void> _uninstall(String id) async {
    final ok = await c.uninstallTool(id);
    if (mounted && ok) await _refresh();
  }

  Future<void> _confirmUninstall(_ToolSpec spec) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: LColors.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: LColors.line),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 410),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '删除 ${spec.name}？',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  '相关功能会立即变为未检测到，可在本面板重新下载（whisper-cli 需手动恢复）。',
                  style: TextStyle(
                    fontSize: 12,
                    color: LColors.muted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    LButton(
                      label: '取消',
                      height: 32,
                      kind: LButtonKind.quiet,
                      onTap: () => Navigator.of(dialogContext).pop(false),
                    ),
                    const SizedBox(width: 8),
                    LButton(
                      label: '删除',
                      icon: Icons.delete_outline_rounded,
                      height: 32,
                      kind: LButtonKind.primary,
                      onTap: () => Navigator.of(dialogContext).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed == true) await _uninstall(spec.id);
  }

  Widget _buildToolRow(
    BuildContext context,
    _ToolSpec spec,
    bool running,
    String? activeId,
  ) {
    final snapshot = _snapshots[spec.id];
    final installed = snapshot?.installed ?? false;
    final isManual = spec.id == 'whisperCli';
    final canAuto = ToolManager.canAutoInstall(spec.id);
    final isActive = running && activeId == spec.id;
    final statusLabel = installed
        ? '已安装${snapshot != null && snapshot.sizeBytes > 0 ? ' · ${formatToolBytes(snapshot.sizeBytes)}' : ''}'
        : isManual
        ? '未检测到'
        : '未安装';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: isActive ? const Color(0x246FBAFF) : LColors.panelSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isActive
              ? LColors.accent.withValues(alpha: 0.22)
              : LColors.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: LColors.panel,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: LColors.line),
                ),
                child: Icon(
                  spec.icon,
                  size: 17,
                  color: installed ? LColors.mint : LColors.muted,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      spec.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      spec.description,
                      style: const TextStyle(
                        fontSize: 11,
                        color: LColors.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              LTag(
                label: statusLabel,
                color: installed
                    ? LColors.mint
                    : (isManual ? LColors.muted : LColors.amber),
                dot: installed,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (snapshot != null && snapshot.detail.isNotEmpty)
                Text(
                  snapshot.detail,
                  style: const TextStyle(fontSize: 10.5, color: LColors.muted2),
                ),
              const Spacer(),
              if (isManual)
                const Text(
                  '需手动安装（源码构建或放入 tools/）',
                  style: TextStyle(fontSize: 11, color: LColors.muted2),
                )
              else if (canAuto) ...[
                if (installed) ...[
                  LButton(
                    label: '删除',
                    icon: Icons.delete_outline_rounded,
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: running ? null : () => _confirmUninstall(spec),
                  ),
                  const SizedBox(width: 6),
                ],
                LButton(
                  label: installed ? '重新下载' : '下载',
                  icon: Icons.download_rounded,
                  height: 30,
                  kind: installed ? LButtonKind.quiet : LButtonKind.primary,
                  onTap: running ? null : () => _install(spec.id),
                ),
              ] else
                const Text(
                  '当前平台请手动安装',
                  style: TextStyle(fontSize: 11, color: LColors.muted2),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProgressCard() {
    String? activeName;
    for (final spec in _toolSpecs) {
      if (spec.id == c.toolJobId) {
        activeName = spec.name;
        break;
      }
    }
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: LColors.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  activeName == null ? '正在下载组件…' : '正在处理 $activeName…',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              LButton(
                label: '取消',
                height: 28,
                kind: LButtonKind.quiet,
                onTap: c.cancelToolJob,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: c.toolJobProgress,
              minHeight: 5,
              backgroundColor: const Color(0x1FFFFFFF),
              valueColor: const AlwaysStoppedAnimation<Color>(LColors.accent),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            c.toolJobMessage ?? '准备中…',
            style: const TextStyle(fontSize: 11, color: LColors.muted),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = (MediaQuery.sizeOf(context).height - 80).clamp(
      420.0,
      780.0,
    );
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final running = c.toolJobRunning;
        return Dialog(
          backgroundColor: LColors.panel,
          insetPadding: const EdgeInsets.all(24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: LColors.line),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 640, maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.build_circle_outlined,
                        size: 20,
                        color: LColors.accent,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '工具与模型管理',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const LTag(label: '应用数据 tools/', color: LColors.muted),
                      const Spacer(),
                      MiniIconButton(
                        icon: Icons.close_rounded,
                        tooltip: running ? '下载进行中，请先取消' : '关闭',
                        onTap: running
                            ? null
                            : () => Navigator.of(context).pop(),
                        size: 28,
                        iconSize: 17,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: LColors.line),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '以下组件按需下载到应用数据目录，不随安装包分发；下载完成后会校验 SHA-256，校验失败会自动丢弃。',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: LColors.muted2,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 22),
                            child: Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: LColors.accent,
                                ),
                              ),
                            ),
                          )
                        else
                          for (final spec in _toolSpecs)
                            _buildToolRow(context, spec, running, c.toolJobId),
                        if (running) _buildProgressCard(),
                        if (!running && c.toolJobError != null) ...[
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0x12FF8F84),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: LColors.danger.withValues(alpha: 0.28),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  size: 16,
                                  color: LColors.danger,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: SelectableText(
                                    c.toolJobError!,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: LColors.danger,
                                      height: 1.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (!running &&
                            c.toolJobMessage != null &&
                            c.toolJobError == null) ...[
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0x149FBEB2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: LColors.mint.withValues(alpha: 0.28),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 16,
                                  color: LColors.mint,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    c.toolJobMessage!,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: LColors.mint,
                                      height: 1.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            LButton(
                              label: '打开工具目录',
                              icon: Icons.folder_open_rounded,
                              height: 32,
                              kind: LButtonKind.quiet,
                              onTap: c.openToolsFolder,
                            ),
                            const SizedBox(width: 6),
                            LButton(
                              label: '重新检测',
                              icon: Icons.refresh_rounded,
                              height: 32,
                              kind: LButtonKind.quiet,
                              onTap: running ? null : _refresh,
                            ),
                            const Spacer(),
                            LButton(
                              label: '关闭',
                              height: 32,
                              kind: LButtonKind.quiet,
                              onTap: running
                                  ? null
                                  : () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '来源：yt-dlp（GitHub）、ffmpeg essentials（gyan.dev + 官方 .sha256）、Whisper tiny（hf-mirror，SHA-256 固定校验）。whisper-cli 需自行构建或手动放置。',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: LColors.muted2,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
