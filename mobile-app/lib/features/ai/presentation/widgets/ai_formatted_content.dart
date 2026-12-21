import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/domain/ai_source_uri.dart';

class AiFormattedContent extends StatefulWidget {
  const AiFormattedContent({
    super.key,
    required this.text,
    required this.textColor,
    this.allowedSourceUrls,
    this.notice,
  });

  final String text;
  final Color textColor;
  final Set<String>? allowedSourceUrls;
  final NoticeAnchor? notice;

  @override
  State<AiFormattedContent> createState() => _AiFormattedContentState();
}

class _AiFormattedContentState extends State<AiFormattedContent> {
  final _localNotice = NoticeAnchor();
  NoticeAnchor get _notice => widget.notice ?? _localNotice;
  final Map<String, TapGestureRecognizer> _links = {};
  String get text => widget.text;
  Color get textColor => widget.textColor;

  void _clearLinks() {
    for (final link in _links.values) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  void didUpdateWidget(covariant AiFormattedContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _clearLinks();
  }

  @override
  void dispose() {
    _clearLinks();
    super.dispose();
  }

  Future<void> _openSource(Uri uri) async {
    _notice.clear();
    _notice.clear();
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      /* Report the launch failure without changing the conversation. */
    }
    if (mounted) {
      _notice.show('Không mở được nguồn tham khảo.');
    }
  }

  List<InlineSpan> _buildBoldSpans(String line) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(
      r'\*\*(.+?)\*\*|\[([^\]\n]{1,250})\]\(((?:[^\s()]|\([^\s()]*\))+)\)',
    );
    var start = 0;
    for (final match in pattern.allMatches(line)) {
      if (match.start > start) {
        spans.add(TextSpan(text: line.substring(start, match.start)));
      }
      if (match.group(2) != null) {
        final label = match.group(2)!;
        final target = match.group(3)!.trim();
        final isInternalPath =
            target.startsWith('/') && !target.startsWith('//');
        final uri = isInternalPath ? null : safeAiSourceUri(target);
        final isAllowed =
            uri != null &&
            (widget.allowedSourceUrls == null ||
                widget.allowedSourceUrls!.contains(uri.toString()));
        spans.add(
          TextSpan(
            text: label,
            style: isAllowed
                ? const TextStyle(
                    color: MetaGymTheme.primary,
                    decoration: TextDecoration.underline,
                  )
                : null,
            recognizer: isAllowed
                ? _links.putIfAbsent(
                    uri.toString(),
                    () =>
                        TapGestureRecognizer()..onTap = () => _openSource(uri),
                  )
                : null,
          ),
        );
      } else {
        spans.add(
          TextSpan(
            children: _buildBoldSpans(match.group(1)!),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      }
      start = match.end;
    }
    if (start < line.length) {
      spans.add(TextSpan(text: line.substring(start)));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: line));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    final widgets = <Widget>[];
    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i];
      final trimmed = raw.trimLeft();
      final isLast = i == lines.length - 1;
      if (trimmed.isEmpty) {
        if (!isLast) widgets.add(const SizedBox(height: 6));
        continue;
      }
      final headingMatch = RegExp(r'^#{1,3}\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        widgets.add(
          Padding(
            padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 4, bottom: 4),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  color: textColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
                children: _buildBoldSpans(headingMatch.group(1)!),
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('> ')) {
        final quoteText = trimmed.substring(2).trim();
        widgets.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            decoration: BoxDecoration(
              color: MetaGymTheme.primary.withValues(alpha: 0.10),
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(8),
              ),
              border: const Border(
                left: BorderSide(color: MetaGymTheme.primary, width: 3),
              ),
            ),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  color: textColor,
                  fontSize: 13.5,
                  height: 1.42,
                ),
                children: _buildBoldSpans(quoteText),
              ),
            ),
          ),
        );
        continue;
      }
      widgets.add(
        Padding(
          padding: EdgeInsets.only(bottom: isLast ? 0 : 3),
          child: Text.rich(
            TextSpan(
              style: TextStyle(color: textColor, fontSize: 14, height: 1.48),
              children: _buildBoldSpans(raw),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [...widgets, if (widget.notice == null) _localNotice.slot(reveal: true)],
    );
  }
}
