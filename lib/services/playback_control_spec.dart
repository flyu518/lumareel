// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart' show Color, IconData, Icons;

import 'playback_loop_mode.dart';

/// Visual state of the subtitle toggle on the player control bar.
///
/// The CC icon is one stable control across the windowed, minimal fullscreen
/// and mini views: clicking it toggles subtitle visibility, while the context
/// menu (right click / long press) opens the track and style dialog.
enum SubtitleButtonState { active, hidden, noSubtitle }

class PlaybackControlSpec {
  const PlaybackControlSpec({
    required this.subtitleState,
    required this.subtitleTooltip,
    required this.subtitleColor,
    required this.subtitleIconName,
    required this.loopTooltip,
    required this.loopIconName,
    required this.loopColor,
    required this.loopShortLabel,
  });

  factory PlaybackControlSpec.forState({
    required bool subtitlesEnabled,
    required bool hasSubtitles,
    required PlaybackLoopMode loopMode,
    required Color accent,
    required Color normal,
    required Color muted,
    required Color disabled,
  }) {
    final state = !hasSubtitles
        ? SubtitleButtonState.noSubtitle
        : subtitlesEnabled
        ? SubtitleButtonState.active
        : SubtitleButtonState.hidden;
    final subtitleColor = switch (state) {
      SubtitleButtonState.active => accent,
      SubtitleButtonState.hidden => normal,
      SubtitleButtonState.noSubtitle => disabled,
    };
    final subtitleIconName = switch (state) {
      SubtitleButtonState.active => 'closed_caption_rounded',
      SubtitleButtonState.hidden => 'closed_caption_off_rounded',
      SubtitleButtonState.noSubtitle => 'closed_caption_outlined',
    };
    final subtitleTooltip = switch (state) {
      SubtitleButtonState.active => '隐藏字幕（右键 / 长按：轨道与样式）',
      SubtitleButtonState.hidden => '显示字幕（右键 / 长按：轨道与样式）',
      SubtitleButtonState.noSubtitle => '未加载字幕（点击导入 / 轨道；右键 / 长按：样式）',
    };
    final loopColor = switch (loopMode) {
      PlaybackLoopMode.off => muted,
      PlaybackLoopMode.list || PlaybackLoopMode.single => accent,
    };
    final loopShortLabel = switch (loopMode) {
      PlaybackLoopMode.off => '不循环',
      PlaybackLoopMode.list => '列表循环',
      PlaybackLoopMode.single => '单视频循环',
    };
    return PlaybackControlSpec(
      subtitleState: state,
      subtitleTooltip: subtitleTooltip,
      subtitleColor: subtitleColor,
      subtitleIconName: subtitleIconName,
      loopTooltip: '${loopMode.cycleTooltip}；右键 / 长按选择循环方式',
      loopIconName: switch (loopMode) {
        PlaybackLoopMode.off => 'repeat_rounded',
        PlaybackLoopMode.list => 'loop_rounded',
        PlaybackLoopMode.single => 'repeat_one_rounded',
      },
      loopColor: loopColor,
      loopShortLabel: loopShortLabel,
    );
  }

  final SubtitleButtonState subtitleState;
  final String subtitleTooltip;
  final Color subtitleColor;
  final String subtitleIconName;
  final String loopTooltip;
  final String loopIconName;
  final Color loopColor;
  final String loopShortLabel;

  IconData get subtitleIcon => switch (subtitleIconName) {
    'closed_caption_off_rounded' => Icons.closed_caption_off_rounded,
    'closed_caption_outlined' => Icons.closed_caption_outlined,
    _ => Icons.closed_caption_rounded,
  };

  IconData get loopIcon => switch (loopIconName) {
    'loop_rounded' => Icons.loop_rounded,
    'repeat_one_rounded' => Icons.repeat_one_rounded,
    _ => Icons.repeat_rounded,
  };
}
