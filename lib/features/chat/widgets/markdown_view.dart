import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme.dart';

/// Clean, monochrome GitHub-Flavored Markdown renderer with copyable code blocks.
class MarkdownView extends StatelessWidget {
  const MarkdownView({
    super.key,
    required this.data,
    this.onTapUrl,
  });

  final String data;
  final Future<void> Function(String url)? onTapUrl;

  Future<void> _handleLink(String text, String? href, String title) async {
    if (href == null || href.trim().isEmpty) return;
    if (onTapUrl != null) {
      await onTapUrl!(href);
      return;
    }
    final uri = Uri.tryParse(href.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final textTheme = Theme.of(context).textTheme;
    final bodyStyle = textTheme.bodyLarge ??
        TextStyle(fontSize: 15.5, height: 1.55, color: colors.ink);

    final styleSheet = MarkdownStyleSheet(
      p: bodyStyle,
      pPadding: const EdgeInsets.only(bottom: 10),
      h1: bodyStyle.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.3,
      ),
      h2: bodyStyle.copyWith(
        fontSize: 18.5,
        fontWeight: FontWeight.w600,
        height: 1.35,
        letterSpacing: -0.2,
      ),
      h3: bodyStyle.copyWith(
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
      h1Padding: const EdgeInsets.only(top: 12, bottom: 6),
      h2Padding: const EdgeInsets.only(top: 10, bottom: 4),
      h3Padding: const EdgeInsets.only(top: 8, bottom: 4),
      a: bodyStyle.copyWith(
        decoration: TextDecoration.underline,
        decorationColor: colors.inkMuted,
      ),
      strong: bodyStyle.copyWith(fontWeight: FontWeight.w600),
      em: bodyStyle.copyWith(fontStyle: FontStyle.italic),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: 13.5,
        color: colors.ink,
        backgroundColor: colors.surfaceSubtle,
      ),
      codeblockDecoration: const BoxDecoration(),
      codeblockPadding: EdgeInsets.zero,
      blockquote: bodyStyle.copyWith(color: colors.inkSecondary),
      blockquotePadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 6,
      ),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: colors.hairline, width: 2.5),
        ),
      ),
      listBullet: bodyStyle.copyWith(color: colors.inkSecondary),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: colors.hairline, width: 0.75),
        ),
      ),
      tableHead: bodyStyle.copyWith(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
      tableBody: bodyStyle.copyWith(fontSize: 13.5),
      tableBorder: TableBorder.all(color: colors.hairline, width: 0.75),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 8,
      ),
      tableHeadAlign: TextAlign.left,
    );

    return MarkdownBody(
      data: data,
      selectable: true,
      softLineBreak: true,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      styleSheet: styleSheet,
      onTapLink: _handleLink,
      builders: <String, MarkdownElementBuilder>{
        'pre': _PreCodeBlockBuilder(),
      },
    );
  }
}

class _PreCodeBlockBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    String? language;
    var rawCode = element.textContent;

    final children = element.children;
    if (children != null && children.length == 1) {
      final child = children.first;
      if (child is md.Element && child.tag == 'code') {
        rawCode = child.textContent;
        final classAttr = child.attributes['class'];
        if (classAttr != null && classAttr.startsWith('language-')) {
          language = classAttr.substring('language-'.length).trim();
        }
      }
    }

    if (rawCode.endsWith('\n')) {
      rawCode = rawCode.substring(0, rawCode.length - 1);
    }

    return _MonochromeCodeBlock(
      code: rawCode,
      language: (language != null && language.isNotEmpty) ? language : null,
    );
  }
}

class _MonochromeCodeBlock extends StatefulWidget {
  const _MonochromeCodeBlock({
    required this.code,
    this.language,
  });

  final String code;
  final String? language;

  @override
  State<_MonochromeCodeBlock> createState() => _MonochromeCodeBlockState();
}

class _MonochromeCodeBlockState extends State<_MonochromeCodeBlock> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.hairline, width: 0.75),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colors.hairline, width: 0.75),
              ),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  widget.language ?? 'code',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    color: colors.inkMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: _copyCode,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          _copied ? Icons.check_rounded : Icons.copy_rounded,
                          size: 13,
                          color: _copied ? colors.ink : colors.inkSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? 'Copied' : 'Copy',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: _copied ? colors.ink : colors.inkSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              widget.code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.5,
                color: colors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
