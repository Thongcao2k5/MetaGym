import 'dart:async';

import 'package:flutter/material.dart';

enum NoticeTone { error, warning, info, success }

/// A local slot keeps feedback in the layout, above the relevant controls.
class NoticeAnchor {
  final _key = GlobalKey<_NoticeSlotState>();

  Widget slot({bool reveal = false}) => _NoticeSlot(key: _key, reveal: reveal);
  void clear() => _key.currentState?.show(null);
  void show(String message, {NoticeTone tone = NoticeTone.error}) =>
      _key.currentState?.show(message, tone);
}

class _NoticeSlot extends StatefulWidget {
  const _NoticeSlot({super.key, required this.reveal});
  final bool reveal;
  @override
  State<_NoticeSlot> createState() => _NoticeSlotState();
}

class _NoticeSlotState extends State<_NoticeSlot> {
  Widget? notice;
  void show(String? text, [NoticeTone tone = NoticeTone.error]) {
    setState(() {
      notice = text == null
          ? null
          : MetaNotice(
              key: UniqueKey(),
              message: text,
              tone: tone,
              onEnd: () => show(null),
            );
    });
    if (text != null && widget.reveal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || notice == null) return;
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) => notice ?? const SizedBox.shrink();
}

class MetaNotice extends StatefulWidget {
  const MetaNotice({
    super.key,
    required this.message,
    required this.tone,
    required this.onEnd,
    this.dismissible = false,
  });
  final String message;
  final NoticeTone tone;
  final VoidCallback onEnd;
  final bool dismissible;
  static const duration = Duration(seconds: 2);

  // Shared actions may be triggered from routes without a dedicated dock.
  // Use one entry per navigator and remove it when the source route changes.
  static final _active = Expando<VoidCallback>();
  static void show(
    BuildContext context,
    String message, {
    NoticeTone tone = NoticeTone.info,
    bool dismissible = false,
    OverlayState? overlay,
  }) {
    if (!context.mounted) return;
    final target = overlay ?? Overlay.maybeOf(context);
    if (target == null || !target.mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _active[target]?.call();
    late final OverlayEntry entry;
    bool removed = false;
    final incoming = route?.animation;
    final outgoing = route?.secondaryAnimation;
    VoidCallback? watch;
    void detach() {
      final listener = watch;
      if (listener == null) return;
      incoming?.removeListener(listener);
      outgoing?.removeListener(listener);
      watch = null;
    }

    void remove() {
      if (removed) return;
      removed = true;
      detach();
      _active[target] = null;
      entry.remove();
      entry.dispose();
    }

    entry = OverlayEntry(
      builder: (ctx) {
        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: IgnorePointer(
                  ignoring: !dismissible,
                  child: MetaNotice(
                    message: message,
                    tone: tone,
                    onEnd: remove,
                    dismissible: dismissible,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    _active[target] = remove;
    target.insert(entry);
    if (route != null) {
      void handleRouteChange() {
        if (!route.isCurrent) remove();
      }

      watch = handleRouteChange;
      outgoing?.addListener(handleRouteChange);
      incoming?.addListener(handleRouteChange);
      entry.addListener(() {
        if (!entry.mounted) detach();
      });
    }
  }

  @override
  State<MetaNotice> createState() => _MetaNoticeState();
}

class _MetaNoticeState extends State<MetaNotice> {
  late final Timer timer;
  bool fading = false;
  @override
  void initState() {
    super.initState();
    timer = Timer(MetaNotice.duration, () {
      if (MediaQuery.disableAnimationsOf(context)) {
        widget.onEnd();
      } else {
        setState(() => fading = true);
      }
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (icon, color) = switch (widget.tone) {
      NoticeTone.error => (
        Icons.error_outline_rounded,
        dark ? const Color(0xffff938b) : const Color(0xffae2b25),
      ),
      NoticeTone.warning => (
        Icons.warning_amber_rounded,
        dark ? const Color(0xffffbd50) : const Color(0xff935300),
      ),
      NoticeTone.success => (
        Icons.check_circle_outline_rounded,
        dark ? const Color(0xff57df95) : const Color(0xff0d7340),
      ),
      NoticeTone.info => (
        Icons.chat_bubble_outline_rounded,
        dark ? const Color(0xffa9c7e8) : const Color(0xff2a5a90),
      ),
    };
    final base = dark ? const Color(0xff0f1115) : const Color(0xfffafafa);
    final media = MediaQuery.of(context);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: fading ? 0 : 1,
      onEnd: () {
        if (fading) widget.onEnd();
      },
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          padding: EdgeInsets.only(
            left: 12,
            right: widget.dismissible ? 0 : 12,
          ),
          decoration: BoxDecoration(
            color: Color.alphaBlend(color.withValues(alpha: .10), base),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Color.alphaBlend(color.withValues(alpha: .34), base),
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight:
                        (media.size.height - media.viewInsets.bottom).clamp(
                          160.0,
                          800.0,
                        ) *
                        .24,
                  ),
                  child: LayoutBuilder(
                    builder: (context, limits) {
                      final style = Theme.of(context).textTheme.bodyMedium!
                          .copyWith(
                            color: color,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                            decoration: TextDecoration.none,
                          );
                      const padding = EdgeInsets.symmetric(vertical: 12);
                      final label = Text(widget.message, style: style);
                      // Only long messages need a separate scrolling surface.
                      final painter = TextPainter(
                        text: TextSpan(text: widget.message, style: style),
                        textDirection: Directionality.of(context),
                        textScaler: media.textScaler,
                      )..layout(maxWidth: limits.maxWidth);
                      final fits =
                          painter.height + padding.vertical <= limits.maxHeight;
                      painter.dispose();
                      if (fits) return Padding(padding: padding, child: label);
                      return SingleChildScrollView(
                        primary: false,
                        padding: padding,
                        child: label,
                      );
                    },
                  ),
                ),
              ),
              if (widget.dismissible)
                IconButton(
                  tooltip: 'Đóng thông báo',
                  onPressed: widget.onEnd,
                  icon: Icon(Icons.close, color: color, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
