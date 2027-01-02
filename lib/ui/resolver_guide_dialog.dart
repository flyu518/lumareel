// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/resolver_rule_examples.dart';
import '../theme.dart';
import 'ai_config_guides.dart';
import 'widgets.dart';

/// In-app guide with copyable rule-pack templates and a save-as-file action.
/// Opened from the 「网页播放解析」 management dialog.
Future<void> showResolverGuideDialog(BuildContext context) async {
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
        constraints: const BoxConstraints(maxWidth: 880, maxHeight: 780),
        child: SizedBox(
          width: 860,
          height: 750,
          child: _ResolverGuideDialog(
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _ResolverGuideDialog extends StatefulWidget {
  const _ResolverGuideDialog({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_ResolverGuideDialog> createState() => _ResolverGuideDialogState();
}

class _ResolverGuideDialogState extends State<_ResolverGuideDialog> {
  String? _message;
  bool _messageIsError = false;
  String? _copiedId;
  String? _savingId;

  void _showMessage(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = error;
    });
  }

  Future<void> _copyExample(ResolverRuleExample example) async {
    try {
      await Clipboard.setData(ClipboardData(text: example.json));
      if (!mounted) return;
      setState(() => _copiedId = example.id);
      _showMessage('已复制示例 ${example.id}，可粘贴到规则文件里再修改。');
    } catch (exception) {
      _showMessage('复制失败：$exception', error: true);
    }
  }

  Future<void> _saveExample(ResolverRuleExample example) async {
    if (_savingId != null) return;
    setState(() => _savingId = example.id);
    try {
      final location = await getSaveLocation(
        suggestedName: example.fileName,
        acceptedTypeGroups: const [
          XTypeGroup(label: '网页解析规则包', extensions: ['json']),
        ],
        confirmButtonText: '保存示例规则',
      );
      if (location == null) return;
      var target = location.path;
      if (!target.toLowerCase().endsWith('.json')) target = '$target.json';
      final file = File(target);
      await file.parent.create(recursive: true);
      await file.writeAsString(example.json, flush: true);
      _showMessage('已保存示例规则：$target。可修改后导入或放进规则目录。');
    } catch (exception) {
      _showMessage('保存失败：$exception', error: true);
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.menu_book_outlined,
                size: 20,
                color: LColors.accent,
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '网页解析规则说明与示例',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      '内置提供方由代码实现；自定义规则包是 JSON 文件，只做声明式匹配与提取，不执行脚本。',
                      style: TextStyle(
                        fontSize: 12,
                        color: LColors.muted,
                        height: 1.5,
                      ),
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
              const SizedBox(width: 6),
              LButton(
                label: 'AI 配置说明',
                icon: Icons.auto_awesome_rounded,
                height: 30,
                onTap: () => showResolverAiGuideDialog(context),
              ),
            ],
          ),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: (_messageIsError ? LColors.danger : LColors.mint)
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: (_messageIsError ? LColors.danger : LColors.mint)
                      .withValues(alpha: 0.28),
                ),
              ),
              child: SelectableText(
                _message!,
                style: TextStyle(
                  fontSize: 11.5,
                  color: _messageIsError ? LColors.danger : LColors.mint,
                  height: 1.45,
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
        const Divider(height: 1, color: LColors.line),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: LColors.panelSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: LColors.line),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '怎么用',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '1. 从下方复制一个示例，或点「保存为规则文件…」保存成 .json。\n'
                        '2. 把 hosts / pathRegex / htmlContains 改成目标站点，再修改 extract；需要选集时填写 episodes。\n'
                        '3. 回到「网页播放解析」点「导入规则包」，或把文件放进规则目录后点「重新加载」。\n'
                        '4. 用「测试 URL」确认命中提供方、流主机与集数；无效规则会在列表下方显示原因。',
                        style: TextStyle(
                          fontSize: 12,
                          color: LColors.muted,
                          height: 1.65,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        '字段速查：match 至少填 hosts（支持 *.example.com）、pathRegex、htmlContains 之一；extract.mode 支持 htmlRegex / jsonScript / postJson；episodes.mode 目前支持 htmlLinks（hrefRegex + numberGroup）。priority 为 1–999，越大越先尝试。规则只允许 http/https，不执行脚本或本地代码，也不能读取本地文件。',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: LColors.muted2,
                          height: 1.6,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '内置提供方（ninePlayData、player_aaaa / player_data）不能直接导出为规则文件；下面第 2、3 个示例分别演示如何用规则包写出同类提取逻辑。自定义规则包可在管理列表里用导出按钮保存为 JSON，方便备份或分享。',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: LColors.muted2,
                          height: 1.6,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '完整字段说明与排查见安装目录中的 RESOLVER_RULES.md（仓库 docs/RESOLVER_RULES.md）。',
                        style: TextStyle(fontSize: 11.5, color: LColors.muted2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                for (final example in resolverRuleExamples) ...[
                  _exampleCard(example),
                  const SizedBox(height: 14),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '示例只匹配 example.com 等演示域名；导入后不会影响你现有的站点，改好域名和提取规则再启用。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: LColors.muted2,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              LButton(label: '关闭', onTap: widget.onClose),
            ],
          ),
        ),
      ],
    );
  }

  Widget _exampleCard(ResolverRuleExample example) {
    final copied = _copiedId == example.id;
    final saving = _savingId == example.id;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
              Expanded(
                child: Text(
                  example.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              LTag(label: example.id, color: LColors.accent),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            example.description,
            style: const TextStyle(
              fontSize: 11.5,
              color: LColors.muted,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 9),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0D1015),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: LColors.line),
            ),
            child: SelectableText(
              example.json,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.2,
                height: 1.55,
                color: Color(0xFFD8DAD2),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              const Spacer(),
              LButton(
                label: copied ? '已复制' : '复制 JSON',
                icon: copied ? Icons.check_rounded : Icons.copy_rounded,
                height: 30,
                kind: LButtonKind.quiet,
                onTap: () => _copyExample(example),
              ),
              const SizedBox(width: 6),
              LButton(
                label: saving ? '保存中…' : '保存为规则文件…',
                icon: Icons.save_alt_rounded,
                height: 30,
                onTap: saving ? null : () => _saveExample(example),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
