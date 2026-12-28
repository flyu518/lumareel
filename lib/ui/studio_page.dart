// ignore_for_file: deprecated_member_use, unnecessary_underscores

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../models/media_item.dart';
import '../models/subtitle_task.dart';
import '../services/providers.dart';
import '../services/subtitle_filter.dart';
import '../services/subtitle_mode.dart';
import '../theme.dart';
import 'subtitle_profile_dialog.dart';
import 'widgets.dart';

// A calmer palette for the Studio tab: warm parchment for active work, muted
// sage for success and soft coral for errors. Brand lime stays only on the
// primary "开始生成字幕" action so the page no longer reads as all green.
const Color _stCalm = Color(0xFFD8D1B8);
const Color _stSage = Color(0xFFA8B6AF);
const Color _stCoral = Color(0xFFDE958C);
const Color _stGray = Color(0xFF8D9499);

class StudioPage extends StatefulWidget {
  const StudioPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  String? _selectedPath;
  String _targetLanguage = subtitleOriginalOnly;
  late final Future<WhisperCppAsrProvider?> _whisperFuture;

  @override
  void initState() {
    super.initState();
    _selectedPath = widget.controller.studioSelectedPath;
    _whisperFuture = WhisperCppAsrProvider.discover();
    _targetLanguage = defaultSubtitleTargetLanguage(
      cloudReady: widget.controller.translationReady,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final translationReady = c.translationReady;
    final effectiveTarget = translationReady
        ? _targetLanguage
        : subtitleOriginalOnly;
    final library = c.libraryItems.where((item) => !item.isRemote).toList();
    MediaItem? selected;
    for (final item in library) {
      if (item.path == _selectedPath) selected = item;
    }
    selected ??= library.isEmpty
        ? null
        : (c.current != null &&
                  library.any((item) => item.path == c.current!.path)
              ? library.firstWhere((item) => item.path == c.current!.path)
              : library.first);
    final isAutoProfile = c.subtitleProfileIds.contains(subtitleProfileAutoId);
    final resolvedProfiles = c.subtitleProfilesForPath(selected?.path ?? '');
    final resolvedProfile = c.subtitleProfileForPath(selected?.path ?? '');
    final profileDiagnostics = c.subtitleProfileDiagnosticsForPath(
      selected?.path ?? '',
    );
    final localAvailable = c.localTranslationAssets != null;
    final cloudAvailable = c.cloudTranslationReady;
    final resolvedNote = resolvedProfile.description.trim().isNotEmpty
        ? resolvedProfile.description.trim()
        : (resolvedProfile.builtin ? '' : '私人配置 · ${resolvedProfile.id}');
    final profileNote = resolvedProfiles.isEmpty
        ? (isAutoProfile ? '自动匹配：未命中关键词 → 默认清理' : '手动选择：默认清理')
        : '${isAutoProfile ? '自动匹配' : '手动选择'} → '
              '${resolvedProfiles.length > 1 ? '已叠加 ${resolvedProfiles.length} 个包：' : ''}'
              '${resolvedProfiles.map((profile) => profile.name).join(' + ')}';
    final profileTooltip = resolvedNote.isEmpty
        ? profileNote
        : '$profileNote\n$resolvedNote';
    final promptStages = <String>[
      if (resolvedProfile.recognizeUserPrompt.trim().isNotEmpty) '识别校对',
      if (resolvedProfile.postTranslateUserPrompt.trim().isNotEmpty) '译后润色',
    ];
    final promptNote = promptStages.isEmpty
        ? ' · 提示词：未启用'
        : ' · 提示词：${promptStages.join(' + ')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LPanel(
          padding: const EdgeInsets.fromLTRB(17, 14, 17, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 17,
                    color: _stCalm,
                  ),
                  const SizedBox(width: 7),
                  const Text(
                    '异步字幕工坊',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const LTag(label: '本地优先', color: LColors.muted, dot: true),
                  const Spacer(),
                  const Text(
                    '抽音 → 识别 → 翻译 → 导出',
                    style: TextStyle(fontSize: 11.5, color: LColors.muted2),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              if (library.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '媒体库还是空的。先打开或下载一个视频，再来生成字幕。',
                    style: TextStyle(fontSize: 13, color: LColors.muted),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      flex: 13,
                      child: _MediaFilterSelector(
                        label: '选择视频',
                        value: selected?.path,
                        items: library,
                        onChanged: (value) {
                          setState(() => _selectedPath = value);
                          widget.controller.studioSelectedPath = value;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 8,
                      child: _Selector(
                        label: '目标语言',
                        value: effectiveTarget,
                        items: [
                          DropdownMenuItem(
                            value: subtitleOriginalOnly,
                            child: Text(
                              '仅识别原文（不翻译）',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                          DropdownMenuItem(
                            value: '简体中文',
                            enabled: translationReady,
                            child: Text('简体中文', style: TextStyle(fontSize: 13)),
                          ),
                          DropdownMenuItem(
                            value: '繁體中文',
                            enabled: translationReady,
                            child: Text('繁體中文', style: TextStyle(fontSize: 13)),
                          ),
                          DropdownMenuItem(
                            value: 'English',
                            enabled: translationReady,
                            child: Text(
                              'English',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                          DropdownMenuItem(
                            value: '日本語',
                            enabled: translationReady,
                            child: Text('日本語', style: TextStyle(fontSize: 13)),
                          ),
                          DropdownMenuItem(
                            value: '한국어',
                            enabled: translationReady,
                            child: Text('한국어', style: TextStyle(fontSize: 13)),
                          ),
                        ],
                        onChanged: (value) => setState(
                          () => _targetLanguage = value ?? subtitleOriginalOnly,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 41,
                      child: LButton(
                        label: '开始生成字幕',
                        icon: Icons.auto_awesome_rounded,
                        kind: LButtonKind.primary,
                        height: 41,
                        onTap: selected == null
                            ? null
                            : () async {
                                await c.startSubtitleJob(
                                  media: selected!,
                                  targetLanguage: effectiveTarget,
                                );
                              },
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 11),
              FutureBuilder<WhisperCppAsrProvider?>(
                future: _whisperFuture,
                builder: (context, snapshot) {
                  final localWhisper = snapshot.data;
                  final localWhisperReady = localWhisper != null;
                  final asrReady = c.localAsrEnabled
                      ? localWhisperReady
                      : c.cloudAsrReady;
                  final asrTag = c.localAsrEnabled
                      ? '识别：本地 Whisper ${localWhisperReady ? '已就绪' : '未检测到'}'
                      : '识别：云端 ASR ${c.cloudAsrReady ? '已配置' : '未配置'}';
                  final asrSummary = c.localAsrEnabled
                      ? (localWhisperReady
                            ? '本地 Whisper · ${p.basename(localWhisper.modelPath)}（不产生云端费用）'
                            : '本地 Whisper（未检测到模型）')
                      : (c.cloudAsrReady
                            ? '云端 ASR · ${c.cloudAsrModel}（${Uri.tryParse(c.effectiveCloudAsrBaseUrl)?.host ?? '云端'}，按服务商计费）'
                            : '云端 ASR 未配置（请在设置 → 云端翻译填写 API Key 与 ASR 模型）');
                  final mtSummary = translationReady
                      ? (c.localTranslationEnabled
                            ? '本地 ${c.localTranslationAssets?.modelLabel ?? '模型'}（不消耗云端额度）'
                            : '云端 ${c.cloudModel}（按服务商计费）')
                      : '仅识别原文';
                  return Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      LTag(
                        label: asrTag,
                        color: asrReady ? _stSage : LColors.amber,
                        dot: true,
                      ),
                      LTag(
                        label: c.localTranslationEnabled
                            ? (c.localTranslationReady
                                  ? '翻译：本地模型 · ${c.localTranslationAssets!.modelLabel}'
                                  : '本地翻译：未找到 llama-server / GGUF')
                            : '翻译：${c.cloudTranslationReady ? '云端 API 已配置' : '未配置云端 API（可仅识别原文）'}',
                        color: translationReady ? _stSage : LColors.amber,
                        dot: true,
                      ),
                      Text(
                        !asrReady
                            ? '识别引擎尚未就绪：$asrSummary。请先在设置中配置，或切回可用的识别引擎。'
                            : '识别：$asrSummary；翻译：$mtSummary。',
                        style: TextStyle(fontSize: 11, color: LColors.muted2),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              FutureBuilder<WhisperCppAsrProvider?>(
                future: _whisperFuture,
                builder: (context, snapshot) {
                  final localWhisper = snapshot.data;
                  final localWhisperReady = localWhisper != null;
                  return Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        size: 15,
                        color: LColors.muted,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        '识别引擎',
                        style: TextStyle(fontSize: 12, color: LColors.muted),
                      ),
                      const SizedBox(width: 8),
                      LButton(
                        key: const ValueKey('asr-engine-local'),
                        label: '本地 Whisper',
                        height: 28,
                        kind: c.localAsrEnabled
                            ? LButtonKind.primary
                            : LButtonKind.quiet,
                        tooltip: localWhisperReady
                            ? '使用本机 whisper.cpp 识别，不产生云端费用'
                            : '未检测到 whisper.cpp / 模型；可在 设置 → 工具与模型 查看',
                        onTap: localWhisperReady
                            ? () async {
                                await c.setLocalAsrEnabled(true);
                                if (mounted) setState(() {});
                              }
                            : null,
                      ),
                      const SizedBox(width: 5),
                      LButton(
                        key: const ValueKey('asr-engine-cloud'),
                        label: '云端 ASR',
                        height: 28,
                        kind: !c.localAsrEnabled
                            ? LButtonKind.primary
                            : LButtonKind.quiet,
                        tooltip: c.cloudAsrReady
                            ? '使用 OpenAI 兼容 /audio/transcriptions：${c.cloudAsrModel}（按服务商计费）'
                            : '请先在 设置 → 云端翻译 填写 API Key 与 ASR 模型',
                        onTap: c.cloudAsrReady
                            ? () async {
                                await c.setLocalAsrEnabled(false);
                                if (mounted) setState(() {});
                              }
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          c.localAsrEnabled
                              ? (localWhisperReady
                                    ? '本地 Whisper · ${p.basename(localWhisper.modelPath)}（不产生云端费用）'
                                    : '本地 Whisper 未就绪')
                              : (c.cloudAsrReady
                                    ? '云端 ASR · ${c.cloudAsrModel}（按服务商计费）'
                                    : '云端 ASR 未配置'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: LColors.muted2,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 15,
                    color: LColors.muted,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '翻译引擎',
                    style: TextStyle(fontSize: 12, color: LColors.muted),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    key: const ValueKey('engine-local'),
                    label: '本地模型',
                    height: 28,
                    kind: c.localTranslationEnabled
                        ? LButtonKind.primary
                        : LButtonKind.quiet,
                    tooltip: localAvailable
                        ? '字幕翻译使用本机 llama-server + GGUF'
                        : '未找到本地翻译模型；可在 设置 → 本地翻译 一键安装或手动放置',
                    onTap: localAvailable
                        ? () async {
                            await c.setLocalTranslationEnabled(true);
                            if (mounted) setState(() {});
                          }
                        : null,
                  ),
                  const SizedBox(width: 5),
                  LButton(
                    key: const ValueKey('engine-cloud'),
                    label: '云端 API',
                    height: 28,
                    kind: !c.localTranslationEnabled
                        ? LButtonKind.primary
                        : LButtonKind.quiet,
                    tooltip: cloudAvailable
                        ? '字幕翻译使用已配置的云端 OpenAI 兼容接口（${c.cloudModel}，按服务商计费）'
                        : '未配置云端翻译；可在 设置 → 云端翻译 保存 API Key',
                    onTap: cloudAvailable
                        ? () async {
                            await c.setLocalTranslationEnabled(false);
                            if (mounted) setState(() {});
                          }
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      c.localTranslationEnabled
                          ? (localAvailable
                                ? '当前使用本地模型（不消耗云端额度）；切换影响之后开始或待翻译的任务'
                                : '已启用本地翻译，但未找到本地模型')
                          : (cloudAvailable
                                ? '当前使用云端 API（${c.cloudModel}，按服务商计费）；切换影响之后开始或待翻译的任务'
                                : '未配置云端 API，只能仅识别原文'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: LColors.muted2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.auto_fix_high_rounded,
                    size: 15,
                    color: LColors.muted,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '优化配置',
                    style: TextStyle(fontSize: 12, color: LColors.muted),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tooltip(
                      message: c.subtitleProfileIssues.isEmpty
                          ? [
                              profileTooltip,
                              if (promptStages.isNotEmpty)
                                '提示词：${promptStages.join(' + ')}',
                              if (profileDiagnostics.isNotEmpty)
                                ...profileDiagnostics,
                            ].join('\n')
                          : c.subtitleProfileIssues.join('\n'),
                      child: Text(
                        c.subtitleProfileIssues.isEmpty
                            ? '$profileNote$promptNote'
                                  '${profileDiagnostics.isEmpty ? '' : ' · 冲突提示 ${profileDiagnostics.length}'}'
                            : '配置问题：${c.subtitleProfileIssues.first}'
                                  '${c.subtitleProfileIssues.length > 1 ? '（另有 ${c.subtitleProfileIssues.length - 1} 条）' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color:
                              c.subtitleProfileIssues.isEmpty &&
                                  profileDiagnostics.isEmpty
                              ? LColors.muted
                              : LColors.amber,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    key: const ValueKey('subtitle-prompts-edit'),
                    label: '编辑提示词',
                    icon: Icons.edit_note_rounded,
                    height: 28,
                    kind: LButtonKind.quiet,
                    tooltip:
                        resolvedProfiles.length == 1 &&
                            !resolvedProfiles.first.builtin
                        ? '编辑当前配置的翻译附加要求、识别后校对与译后润色提示词'
                        : (resolvedProfiles.length > 1
                              ? '当前叠加了多个包；点击新建提示词配置，或到「管理优化配置」逐个编辑已有包'
                              : '当前配置没有启用提示词；点击新建一个可用的私人提示词配置'),
                    onTap: () async {
                      await showSubtitlePromptEditorDialog(
                        context,
                        c,
                        mediaPath: selected?.path,
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                  const SizedBox(width: 7),
                  LButton(
                    key: const ValueKey('subtitle-profile-manage'),
                    label: '管理优化配置',
                    icon: Icons.tune_rounded,
                    height: 28,
                    onTap: () => showSubtitleProfileDialog(
                      context,
                      c,
                      mediaPath: selected?.path,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: LPanel(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.queue_music_rounded,
                      size: 17,
                      color: _stCalm,
                    ),
                    const SizedBox(width: 7),
                    const Text(
                      '字幕任务队列',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    LTag(
                      label: c.subtitleTasks.isEmpty
                          ? '暂无任务'
                          : '${c.subtitleTasks.length} 个任务',
                      color: c.subtitleTasks.isEmpty ? LColors.muted : _stSage,
                      dot: c.subtitleTasks.isNotEmpty,
                    ),
                    const Spacer(),
                    if (c.subtitleTasks.any((task) => task.isCompleted)) ...[
                      LButton(
                        key: const ValueKey('clear-completed-subtitles'),
                        label: '清理已完成',
                        icon: Icons.cleaning_services_rounded,
                        height: 26,
                        kind: LButtonKind.quiet,
                        tooltip: '只移除任务记录，不删除已导出的 SRT 文件',
                        onTap: c.clearCompletedSubtitleTasks,
                      ),
                      const SizedBox(width: 8),
                    ],
                    const Text(
                      '识别 / 翻译错开排队 · 重启可恢复',
                      style: TextStyle(fontSize: 11.5, color: LColors.muted2),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: c.subtitleTasks.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.subtitles_off_outlined,
                                size: 34,
                                color: LColors.muted2,
                              ),
                              SizedBox(height: 9),
                              Text(
                                '还没有字幕任务',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: LColors.muted,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                '选择视频与目标语言，点「开始生成字幕」；任务会在后台异步完成。',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: LColors.muted2,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.only(bottom: 4, right: 2),
                          itemCount: c.subtitleTasks.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) => _TaskCard(
                            controller: c,
                            task: c.subtitleTasks[index],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Searchable/filterable video selector for the Studio. The field itself is
/// editable (enableFilter) and the menu scrolls, so a large media library can be
/// narrowed by title, filename or episode marker before selecting a video.
class _MediaFilterSelector extends StatelessWidget {
  const _MediaFilterSelector({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final List<MediaItem> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return DropdownMenu<String>(
          key: ValueKey('studio-media-filter-${value ?? ''}'),
          initialSelection: value,
          enableFilter: true,
          enableSearch: true,
          requestFocusOnTap: true,
          width: constraints.maxWidth,
          menuHeight: 360,
          label: Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: LColors.muted2),
          ),
          hintText: '搜索片名 / 文件名 / 集号',
          textStyle: const TextStyle(fontSize: 13, color: LColors.text),
          leadingIcon: const Icon(
            Icons.search_rounded,
            size: 16,
            color: LColors.muted,
          ),
          trailingIcon: const Icon(
            Icons.expand_more_rounded,
            size: 16,
            color: LColors.muted,
          ),
          selectedTrailingIcon: const Icon(
            Icons.expand_less_rounded,
            size: 16,
            color: LColors.muted,
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFF121417),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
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
              borderSide: BorderSide(
                color: LColors.accent.withValues(alpha: 0.5),
              ),
            ),
          ),
          menuStyle: MenuStyle(
            backgroundColor: const WidgetStatePropertyAll(LColors.panel),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: LColors.line),
              ),
            ),
          ),
          dropdownMenuEntries: [
            for (final item in items)
              DropdownMenuEntry<String>(
                value: item.path,
                label: '${item.title}  ·  ${item.fileName}',
                style: MenuItemButton.styleFrom(foregroundColor: LColors.text),
              ),
          ],
          onSelected: (selected) {
            if (selected != null) onChanged(selected);
          },
        );
      },
    );
  }
}

class _Selector extends StatelessWidget {
  const _Selector({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 41,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF121417),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LColors.line),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: LColors.muted2),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                dropdownColor: LColors.panel,
                icon: const Icon(
                  Icons.expand_more_rounded,
                  size: 16,
                  color: LColors.muted,
                ),
                style: const TextStyle(fontSize: 13, color: LColors.text),
                items: items,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.controller, required this.task});

  final LumareelController controller;
  final SubtitleTask task;

  @override
  Widget build(BuildContext context) {
    final color = task.isCompleted
        ? _stSage
        : task.isFailed
        ? _stCoral
        : task.isRunning
        ? _stCalm
        : _stGray;
    final statusLabel = switch (task.stage) {
      SubtitleStage.queued => '排队中',
      SubtitleStage.extracting => '抽音中',
      SubtitleStage.transcribing => '识别中',
      SubtitleStage.waitingTranslation => '待翻译',
      SubtitleStage.translating => '翻译中',
      SubtitleStage.optimizing => '优化中',
      SubtitleStage.exporting => '导出中',
      SubtitleStage.completed => '已完成',
      SubtitleStage.failed => '失败',
    };
    var currentStep = 0;
    switch (task.stage) {
      case SubtitleStage.extracting:
        currentStep = 0;
      case SubtitleStage.transcribing:
        currentStep = 1;
      case SubtitleStage.waitingTranslation:
        currentStep = 2;
      case SubtitleStage.translating:
        currentStep = 2;
      case SubtitleStage.optimizing:
        currentStep = task.progress < 0.6 ? 1 : 2;
      case SubtitleStage.exporting:
        currentStep = 3;
      case SubtitleStage.completed:
        currentStep = 4;
      case SubtitleStage.failed:
        currentStep = task.progress < 0.22 ? 0 : (task.progress < 0.66 ? 1 : 2);
      case SubtitleStage.queued:
        currentStep = -1;
    }
    const steps = ['抽音', '识别', '翻译', '导出'];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 11, 10),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: task.isRunning
              ? _stCalm.withValues(alpha: 0.18)
              : LColors.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: color.withValues(alpha: 0.14)),
                ),
                child: Icon(
                  task.isCompleted
                      ? Icons.check_rounded
                      : task.isFailed
                      ? Icons.error_outline_rounded
                      : Icons.auto_awesome_rounded,
                  size: 18,
                  color: color,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            task.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        LTag(
                          label: statusLabel,
                          color: color,
                          dot:
                              task.stage == SubtitleStage.queued ||
                              task.isRunning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '目标：${task.targetLanguage}${task.useTranslation ? '' : ' · 不翻译'} · 输出原文 / 译文 / 双语 SRT',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: LColors.muted2,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _TaskMetaChip(
                          icon: Icons.graphic_eq_rounded,
                          label: '识别：${task.asrModel ?? '未记录（旧任务）'}',
                          color: LColors.muted,
                        ),
                        _TaskMetaChip(
                          icon:
                              task.translatorModel != null &&
                                  task.translatorModel!.startsWith('云端')
                              ? Icons.cloud_outlined
                              : Icons.translate_rounded,
                          label:
                              '翻译：${task.translatorModel ?? (task.useTranslation ? '未记录（旧任务）' : '仅识别原文')}',
                          color:
                              task.translatorModel != null &&
                                  task.translatorModel!.startsWith('云端')
                              ? LColors.amber
                              : _stSage,
                        ),
                        _TaskMetaChip(
                          icon: Icons.tune_rounded,
                          label: '优化：${task.optimizationProfile ?? '默认清理'}',
                          color: LColors.muted,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (task.isFailed)
                LButton(
                  label: '重试',
                  icon: Icons.refresh_rounded,
                  height: 28,
                  kind: LButtonKind.ghost,
                  onTap: () => controller.retrySubtitleTask(task.id),
                ),
              if (task.isCompleted)
                LButton(
                  label: '在播放器加载',
                  icon: Icons.play_arrow_rounded,
                  height: 28,
                  kind: LButtonKind.ghost,
                  onTap: () => controller.loadSubtitleTask(task),
                ),
              if (!task.isRunning) ...[
                const SizedBox(width: 4),
                MiniIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: '移除记录',
                  onTap: () => controller.removeSubtitleTask(task.id),
                  size: 28,
                  iconSize: 16,
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < steps.length; i++) ...[
                Icon(
                  i < currentStep
                      ? Icons.check_circle_rounded
                      : i == currentStep && task.isRunning
                      ? (task.stage == SubtitleStage.waitingTranslation
                            ? Icons.schedule_rounded
                            : Icons.radio_button_checked_rounded)
                      : Icons.radio_button_unchecked_rounded,
                  size: 13,
                  color: i < currentStep || task.isCompleted
                      ? _stSage
                      : i == currentStep
                      ? color
                      : LColors.muted2,
                ),
                const SizedBox(width: 4),
                Text(
                  steps[i],
                  style: TextStyle(
                    fontSize: 11.5,
                    color: i <= currentStep || task.isCompleted
                        ? LColors.muted
                        : LColors.muted2,
                  ),
                ),
                if (i < steps.length - 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 12,
                      color: LColors.muted2,
                    ),
                  ),
              ],
              const Spacer(),
              Text(
                '${(task.progress.clamp(0.0, 1.0) * 100).round()}%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: task.progress.clamp(0.0, 1.0),
              minHeight: 3.5,
              backgroundColor: const Color(0x14FFFFFF),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          if (task.isFailed && task.error != null) ...[
            const SizedBox(height: 6),
            SelectableText(
              task.error!,
              style: const TextStyle(
                fontSize: 11.5,
                color: _stCoral,
                height: 1.45,
              ),
            ),
          ],
          if (task.isCompleted && task.originalPath != null) ...[
            const SizedBox(height: 5),
            Text(
              '已导出：${task.dualPath ?? task.originalPath}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: LColors.muted2),
            ),
          ],
        ],
      ),
    );
  }
}

class _TaskMetaChip extends StatelessWidget {
  const _TaskMetaChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: color.withValues(alpha: 0.14)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 11, color: color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: color,
                    fontWeight: FontWeight.w500,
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
