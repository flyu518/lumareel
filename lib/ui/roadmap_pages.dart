// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../theme.dart';
import 'widgets.dart';

class RoadmapPage extends StatelessWidget {
  const RoadmapPage({super.key, required this.controller, required this.section});

  final LumareelController controller;
  final AppSection section;

  @override
  Widget build(BuildContext context) {
    final data = _roadmapData[section] ?? _roadmapData[AppSection.lists]!;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LPanel(
            padding: const EdgeInsets.all(22),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: LColors.limeSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: LColors.lime.withValues(alpha: 0.18)),
                  ),
                  child: Icon(data.icon, color: LColors.lime, size: 24),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(data.kicker, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 1.7, color: LColors.lime)),
                          const SizedBox(width: 9),
                          const LTag(label: '下一阶段', color: LColors.amber, dot: true),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(data.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Text(data.description, style: const TextStyle(fontSize: 12.5, color: LColors.muted, height: 1.65)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < data.points.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(
                  child: LPanel(
                    padding: const EdgeInsets.all(17),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(data.points[i].icon, size: 17, color: LColors.mint),
                            const SizedBox(width: 7),
                            Expanded(child: Text(data.points[i].title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Text(data.points[i].body, style: const TextStyle(fontSize: 11.5, color: LColors.muted, height: 1.65)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: LColors.panelSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: LColors.line),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 16, color: LColors.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '当前版本先打通本地播放、字幕挂载与续播。功能设计已记录在 docs/PRODUCT_PLAN.md，后续阶段会按“能力提供方 + 可选组件包”的方式接入。',
                    style: const TextStyle(fontSize: 11, color: LColors.muted, height: 1.55),
                  ),
                ),
                const SizedBox(width: 10),
                LButton(label: '回到播放', icon: Icons.play_arrow_rounded, height: 32, onTap: () => controller.setSection(AppSection.player)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoadmapPoint {
  const _RoadmapPoint(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

class _RoadmapData {
  const _RoadmapData(this.kicker, this.title, this.description, this.icon, this.points);
  final String kicker;
  final String title;
  final String description;
  final IconData icon;
  final List<_RoadmapPoint> points;
}

const _roadmapData = <AppSection, _RoadmapData>{
  AppSection.lists: _RoadmapData(
    '列表与剧集',
    '视频列表与剧集',
    '把想一起看的作品放进视频列表，把一部剧的分集收进剧集列表。一个视频可以同时属于多个列表，播放时自动连播或手动选集。',
    Icons.format_list_bulleted_rounded,
    [
      _RoadmapPoint(Icons.travel_explore_rounded, 'URL 列表识别', '解析播放列表 / 剧集元数据；识别到多集时弹出确认框，由你勾选要加入的剧集、是否自动连播。'),
      _RoadmapPoint(Icons.view_list_rounded, '当前视频剧集抽屉', '显示第几集 / 共几集、已看状态、上一集 / 下一集、自动连播开关，点击即可切集。'),
      _RoadmapPoint(Icons.playlist_add_rounded, '视频列表管理', '新建、导入 M3U / JSON、排序、一个视频加入多个列表，并同步到 SQLite。'),
    ],
  ),
  AppSection.downloads: _RoadmapData(
    '下载队列',
    '下载',
    '粘贴链接后由 yt-dlp 解析标题、格式与可用清晰度，确认后再交给下载队列。任务可暂停、取消、重试，重启后继续。',
    Icons.download_rounded,
    [
      _RoadmapPoint(Icons.link_rounded, '解析与格式选择', '解析后先展示清晰度、大小、编码，再选择最佳 / 1080p / 720p / 仅音频，而不是直接开始下载。'),
      _RoadmapPoint(Icons.queue_rounded, '持久下载队列', '进度、速度、剩余时间、暂停 / 继续 / 取消 / 重试；队列写入本地数据库，重启可恢复。'),
      _RoadmapPoint(Icons.subtitles_rounded, '下载后进入字幕工坊', '完成后自动加入媒体库；可由你在下载设置里决定是否自动排入字幕任务。'),
    ],
  ),
  AppSection.studio: _RoadmapData(
    '字幕工坊',
    '异步字幕工坊',
    '不把语音识别塞进播放过程：下载或打开视频后，由后台队列完成识别、翻译和导出，生成原文 / 译文 / 双语 SRT。',
    Icons.auto_awesome_rounded,
    [
      _RoadmapPoint(Icons.mic_rounded, '本地识别与翻译', 'Whisper / llama.cpp 等作为可选组件包安装；模型与线程数由你选择，识别和翻译在独立进程中运行。'),
      _RoadmapPoint(Icons.cloud_outlined, '云端能力可选', '每个任务可以独立选择本地或云端提供方；API 密钥存入系统钥匙串，失败可重试或切回本地。'),
      _RoadmapPoint(Icons.description_outlined, '多格式导出', '生成 .srt 原文、.zh.srt 译文、.dual.srt 双语；可选 ASS，并自动被播放器识别挂载。'),
    ],
  ),
  AppSection.settings: _RoadmapData(
    '偏好设置',
    '设置',
    '设置分为本地优先、云端 API、工具与快捷键、组件包管理几个区块。当前第一阶段只接入了基础播放设置。',
    Icons.tune_rounded,
    [
      _RoadmapPoint(Icons.shield_outlined, '本地优先', '字幕与媒体默认只在本机处理；云端能力需要主动开启，并明确提示会上传什么。'),
      _RoadmapPoint(Icons.key_outlined, '密钥安全', '未来云端 API 密钥通过 Windows 凭据管理器 / macOS 钥匙串保存，不写入设置文件或日志。'),
      _RoadmapPoint(Icons.extension_outlined, '插件与组件包', '模型、运行时、语音识别 / 翻译 / 下载提供方作为可选组件安装或替换；核心播放稳定优先。'),
    ],
  ),
};

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LPanel(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.shield_outlined, size: 18, color: LColors.mint),
                          const SizedBox(width: 8),
                          const Text('本地优先', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                          const Spacer(),
                          const LTag(label: '默认开启', color: LColors.mint, dot: true),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text('媒体文件、播放进度、字幕与设置只保存在本机。需要联网时再明确选择操作。', style: TextStyle(fontSize: 11.5, color: LColors.muted, height: 1.65)),
                      const SizedBox(height: 12),
                      _SettingRow(
                        title: '字幕叠加',
                        subtitle: '显示已加载的字幕；关闭后保留字幕文件',
                        trailing: Switch.adaptive(
                          value: controller.subtitlesEnabled,
                          activeTrackColor: LColors.lime,
                          activeThumbColor: const Color(0xFF11170B),
                          onChanged: controller.hasMedia ? (_) => controller.toggleSubtitles() : null,
                        ),
                      ),
                      const Divider(height: 20, color: LColors.line),
                      _SettingRow(
                        title: '自动加载同目录字幕',
                        subtitle: '视频名.srt / .zh.srt / .dual.srt',
                        trailing: const LTag(label: '已启用', color: LColors.mint),
                      ),
                      const Divider(height: 20, color: LColors.line),
                      _SettingRow(
                        title: '继续上次播放位置',
                        subtitle: '退出或切换视频时保存进度',
                        trailing: const LTag(label: '已启用', color: LColors.mint),
                      ),
                      const Divider(height: 20, color: LColors.line),
                      _SettingRow(
                        title: '剪贴板视频链接监听',
                        subtitle: '复制视频链接后，在应用右下角弹出播放提示',
                        trailing: Switch.adaptive(
                          value: controller.clipboardMonitoring,
                          activeTrackColor: LColors.lime,
                          activeThumbColor: const Color(0xFF11170B),
                          onChanged: (value) => controller.setClipboardMonitoring(value),
                        ),
                      ),
                      const Divider(height: 20, color: LColors.line),
                      _SettingRow(
                        title: '自动连播',
                        subtitle: '剧集或视频列表播放结束后自动播放下一项',
                        trailing: Switch.adaptive(
                          value: controller.autoNext,
                          activeTrackColor: LColors.lime,
                          activeThumbColor: const Color(0xFF11170B),
                          onChanged: (value) => controller.setAutoNext(value),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: LPanel(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 18, color: LColors.muted),
                          const SizedBox(width: 8),
                          const Text('关于 Lumareel', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const _InfoLine(label: '版本', value: '0.8.0 · 录制片段'),
                      const _InfoLine(label: 'Flutter', value: '3.50.4 / Dart 3.14.4'),
                      const _InfoLine(label: '播放引擎', value: 'media_kit 2.0.1 · libmpv'),
                      const _InfoLine(label: '本地存储', value: 'SQLite · lumareel.sqlite'),
                      const _InfoLine(label: '平台', value: 'Windows 优先 · macOS 已预留'),
                      const _InfoLine(label: '许可证', value: '待确认（ffmpeg / libmpv）'),
                      const SizedBox(height: 10),
                      const Text(
                        '目前版本：本地/在线播放、字幕、媒体库、视频列表、剧集、下载、异步字幕工坊、截图/片头片尾/A-B、剪贴板与快速打开、极简全屏、悬停帧预览、录制片段均已接入。能力提供方组件包、书签与安装包在后续阶段继续。',
                        style: TextStyle(fontSize: 11, color: LColors.muted2, height: 1.6),
                      ),
                      const SizedBox(height: 12),
                      LButton(label: '查看完整路线图', icon: Icons.map_outlined, height: 32, onTap: () => controller.setSection(AppSection.lists)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LPanel(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(Icons.extension_outlined, size: 18, color: LColors.lime),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('能力提供方与可选组件包（下一阶段）', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(
                        '语音识别、翻译、下载与模型运行时将按“能力接口 + 可选组件包”接入：基础包轻量，模型与运行时按需安装和替换；不把任意 Dart 代码作为插件加载。',
                        style: const TextStyle(fontSize: 11, color: LColors.muted, height: 1.6),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                const LTag(label: '已确定方向', color: LColors.lime),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.title, required this.subtitle, required this.trailing});

  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(fontSize: 10.5, color: LColors.muted2)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        trailing,
      ],
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 68, child: Text(label, style: const TextStyle(fontSize: 10.5, color: LColors.muted2))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 10.5, color: LColors.muted))),
        ],
      ),
    );
  }
}
