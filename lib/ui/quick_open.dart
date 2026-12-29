// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:pasteboard/pasteboard.dart';

import '../app_controller.dart';
import '../theme.dart';
import 'dialogs.dart';
import 'url_resolve_flow.dart';
import 'widgets.dart';

Future<void> showQuickOpenDialog(
  BuildContext context,
  LumareelController controller,
) async {
  final hostContext = context;
  final input = TextEditingController();
  String? error;
  var busy = false;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> pasteClipboard() async {
            try {
              final text = await Pasteboard.text;
              if (text == null || text.trim().isEmpty) {
                setState(() => error = '剪贴板里没有文本');
                return;
              }
              input.text = text.trim();
              input.selection = TextSelection(
                baseOffset: 0,
                extentOffset: input.text.length,
              );
              setState(() => error = null);
            } catch (_) {
              setState(() => error = '无法读取剪贴板');
            }
          }

          Future<void> submit() async {
            if (busy) return;
            final raw = input.text.trim();
            if (raw.isEmpty) {
              setState(() => error = '请先粘贴一个视频链接');
              return;
            }
            setState(() => busy = true);
            Navigator.of(dialogContext).pop();
            await resolveUrlForPlayback(hostContext, controller, raw);
          }

          return Dialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: LColors.line),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 15),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: LColors.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: LColors.accent.withValues(alpha: 0.16),
                            ),
                          ),
                          child: const Icon(
                            Icons.link_rounded,
                            size: 18,
                            color: LColors.accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '快速打开',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                '粘贴视频链接，解析后选择播放或导入剧集',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: LColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        MiniIconButton(
                          icon: Icons.close_rounded,
                          tooltip: '关闭',
                          onTap: () => Navigator.of(dialogContext).pop(),
                          size: 28,
                          iconSize: 17,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: input,
                      autofocus: true,
                      enabled: !busy,
                      style: const TextStyle(fontSize: 14),
                      decoration: lInputDecoration('粘贴视频页面链接，或 HLS / MP4 直链…'),
                      onSubmitted: (_) => submit(),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 7),
                      Text(
                        error!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: LColors.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    const LInfoDisclosure(
                      label: '说明',
                      text: '会先用本机 yt-dlp 解析，网页播放页再交给解析提供方 / 规则包；解析期间窗口顶部固定显示进度，完成后弹窗提示。单集可直接播放，多集可导入为视频列表。',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        LButton(
                          label: '从剪贴板粘贴',
                          icon: Icons.content_paste_rounded,
                          height: 33,
                          onTap: busy ? null : pasteClipboard,
                        ),
                        const Spacer(),
                        LButton(
                          label: '取消',
                          onTap: busy
                              ? null
                              : () => Navigator.of(dialogContext).pop(),
                        ),
                        const SizedBox(width: 8),
                        LButton(
                          label: '解析',
                          icon: Icons.search_rounded,
                          height: 34,
                          kind: LButtonKind.primary,
                          onTap: busy ? null : submit,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
  input.dispose();
}
