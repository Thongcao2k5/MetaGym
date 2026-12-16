import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';

/// Shared conversation workspace. Styling stays with the existing app theme.
class AiConversationsPage extends StatefulWidget {
  const AiConversationsPage({
    this.service,
    this.bottomPadding,
    this.coachMode,
    this.isActive = true,
    this.onHistoryVisibilityChanged,
    super.key,
  });
  final AiService? service;
  final double? bottomPadding;
  final bool? coachMode;
  final bool isActive;
  final ValueChanged<bool>? onHistoryVisibilityChanged;
  @override
  State<AiConversationsPage> createState() => _AiConversationsPageState();
}

class _AiConversationsPageState extends State<AiConversationsPage> {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _search = TextEditingController();
  Timer? _debounce;
  AiService? _service;
  List<AiConversation> _items = const [];
  AiConversation? _activeConversation;
  bool _loading = false,
      _saving = false,
      _loadingMore = false,
      _hasMore = false,
      _hasSearchQuery = false;
  int _page = 1, _chatEpoch = 0, _loadVersion = 0;
  String? _error;
  bool _resolveCoachHeader(BuildContext context) =>
      widget.coachMode ??
      (optionalProvider<SessionController>(context)?.user?.role ==
          UserRole.coach);

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final hasQuery = _search.text.isNotEmpty;
      if (mounted && hasQuery != _hasSearchQuery) {
        setState(() => _hasSearchQuery = hasQuery);
      }
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 250), () {
        if (mounted) _load();
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = widget.service ?? optionalProvider<AiService>(context);
    if (identical(next, _service)) return;
    _service = next;
    _items = const [];
    _activeConversation = null;
    _chatEpoch++;
    if (next != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void didUpdateWidget(covariant AiConversationsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) _startNew();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _startNew() {
    _scaffold.currentState?.closeDrawer();
    setState(() {
      _activeConversation = null;
      _chatEpoch++;
    });
  }

  Future<void> _load({bool more = false}) async {
    final service = _service;
    if (service == null || (more && (_loading || _loadingMore))) return;
    final version = ++_loadVersion;
    final page = more ? _page + 1 : 1;
    final query = _search.text.trim();
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
      _error = null;
    });
    try {
      final items = service is AiConversationSearchService
          ? await (service as AiConversationSearchService).searchConversations(
              query,
              page,
            )
          : await service.getConversations(page);
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _items = more
            ? [
                ..._items,
                ...items.where((i) => !_items.any((old) => old.id == i.id)),
              ]
            : items;
        _page = page;
        _hasMore = items.length == 20;
        final selected = _activeConversation;
        if (selected != null) {
          for (final item in items) {
            if (item.id == selected.id) _activeConversation = item;
          }
        }
      });
    } on ApiException catch (e) {
      if (mounted && version == _loadVersion) {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (mounted && version == _loadVersion) {
        setState(() => _error = 'Không tải được hội thoại AI.');
      }
    } finally {
      if (mounted && version == _loadVersion) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _created(AiConversation conversation) {
    setState(() {
      _activeConversation = conversation;
      _items = [conversation, ..._items.where((i) => i.id != conversation.id)];
    });
  }

  void _select(AiConversation item) {
    setState(() {
      _activeConversation = item;
      _chatEpoch++;
    });
    _scaffold.currentState?.closeDrawer();
  }

  void _showHistory() {
    FocusScope.of(context).unfocus();
    _scaffold.currentState?.openDrawer();
    if (_error == null) unawaited(_load());
  }

  Future<void> _rename(AiConversation item) async {
    if (_saving || _service == null) return;
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final form = GlobalKey<FormState>();
    var title = item.title;
    final newTitle = await MetaGymNavigation.showDialogOnce<String>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isLight ? colors.surface : colors.overlayGlass,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
          side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
        ),
        title: Text(
          'Đổi tên hội thoại',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: title,
            maxLength: 150,
            style: TextStyle(color: colors.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              labelText: 'Tên hội thoại',
              labelStyle: TextStyle(color: colors.textWarmMuted, fontSize: 14),
              filled: true,
              fillColor: colors.metricPanelBg,
              counterStyle: TextStyle(
                color: colors.textSecondary,
                fontSize: 11,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                borderSide: BorderSide(color: colors.metricPanelBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                borderSide: BorderSide(color: colors.metricPanelBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                borderSide: const BorderSide(
                  color: MetaGymTheme.primary,
                  width: 1.5,
                ),
              ),
            ),
            onChanged: (value) => title = value,
            validator: (value) =>
                (value?.trim().isEmpty ?? true) ? 'Nhập tên hội thoại.' : null,
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: MetaGymTheme.primary,
              foregroundColor: MetaGymTheme.onPrimary,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              ),
            ),
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, title.trim());
              }
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (newTitle == null || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await _service!.rename(item.id, newTitle);
      if (mounted) {
        setState(() {
          _items = [
            for (final existing in _items)
              existing.id == item.id ? updated : existing,
          ];
          if (_activeConversation?.id == item.id) {
            _activeConversation = updated;
          }
        });
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không đổi tên được hội thoại.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(AiConversation item) async {
    if (_saving || _service == null) return;
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final confirmed = await MetaGymNavigation.showDialogOnce<bool>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isLight ? colors.surface : colors.overlayGlass,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
          side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
        ),
        title: Text(
          'Xóa hội thoại AI?',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          'Hội thoại “${item.title}” sẽ không còn trong danh sách.',
          style: TextStyle(
            color: colors.textWarmMuted,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: MetaGymTheme.onPrimary,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _service!.delete(item.id);
      if (mounted) {
        setState(() {
          _items = [
            for (final existing in _items)
              if (existing.id != item.id) existing,
          ];
          if (_activeConversation?.id == item.id) {
            _activeConversation = null;
            _chatEpoch++;
          }
        });
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không xóa được hội thoại.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _history(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final query = _search.text.trim().toLowerCase();
    final items = _items
        .where(
          (i) =>
              _service is AiConversationSearchService ||
              i.title.toLowerCase().contains(query),
        )
        .toList();
    final drawerWidth = math.min(
      MediaQuery.sizeOf(context).width * 0.84,
      340.0,
    );

    return Drawer(
      key: const Key('ai-history-drawer'),
      width: drawerWidth,
      backgroundColor: isLight ? colors.surface : colors.overlayGlass,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(
              color: isLight ? colors.border : colors.overlayGlassBorder,
            ),
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: isLight
                            ? colors.metricPanelBg
                            : const Color(0xFF261E1A),
                        borderRadius: BorderRadius.circular(
                          MetaGymTheme.radiusSm,
                        ),
                        border: Border.all(
                          color: MetaGymTheme.primary.withValues(alpha: 0.4),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const MetaGymIcon(
                        MetaGymIcons.navAiEmblem,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Lịch sử hội thoại',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    MetaGymCircleIconButton(
                      svgAsset: MetaGymIcons.commonClose,
                      icon: Icons.close_rounded,
                      tooltip: 'Đóng lịch sử',
                      onTap: () => _scaffold.currentState?.closeDrawer(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                child: TextField(
                  key: const Key('ai-history-search'),
                  controller: _search,
                  style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Tìm hội thoại',
                    hintStyle: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 14,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: colors.textSecondary,
                      size: 20,
                    ),
                    suffixIcon: _hasSearchQuery
                        ? IconButton(
                            tooltip: 'Xóa tìm kiếm',
                            onPressed: () {
                              _debounce?.cancel();
                              _search.clear();
                              unawaited(_load());
                            },
                            icon: Icon(
                              Icons.close_rounded,
                              color: colors.textSecondary,
                              size: 18,
                            ),
                          )
                        : null,
                    filled: true,
                    fillColor: colors.metricPanelBg,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        MetaGymTheme.radiusInput,
                      ),
                      borderSide: BorderSide(color: colors.metricPanelBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        MetaGymTheme.radiusInput,
                      ),
                      borderSide: BorderSide(color: colors.metricPanelBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        MetaGymTheme.radiusInput,
                      ),
                      borderSide: BorderSide(color: colors.focus, width: 2),
                    ),
                  ),
                ),
              ),
              if (_loading)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: MetaGymTheme.primary,
                  backgroundColor: colors.metricPanelBg,
                )
              else
                Divider(color: colors.border.withValues(alpha: 0.7), height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(0, 6, 0, 16),
                  children: [
                    if (_error != null) _buildDrawerErrorCard(colors, isLight),
                    if (_loading && items.isEmpty)
                      _buildDrawerSkeleton()
                    else if (!_loading && items.isEmpty && _error == null)
                      _buildDrawerEmptyState(colors, query),
                    for (var i = 0; i < items.length; i++) ...[
                      _buildHistoryRow(
                        colors: colors,
                        isLight: isLight,
                        item: items[i],
                      ),
                    ],
                    if (_hasMore)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: colors.primaryText,
                            minimumSize: const Size(double.infinity, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                MetaGymTheme.radiusInput,
                              ),
                            ),
                          ),
                          onPressed: _loadingMore
                              ? null
                              : () => _load(more: true),
                          child: Text(_loadingMore ? 'Đang tải…' : 'Tải thêm'),
                        ),
                      ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: colors.border.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('ai-drawer-new'),
                      style: FilledButton.styleFrom(
                        backgroundColor: MetaGymTheme.brandOrangeAccessible,
                        foregroundColor: MetaGymTheme.onPrimary,
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            MetaGymTheme.radiusInput,
                          ),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _startNew,
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: const Text(
                        'Cuộc trò chuyện mới',
                        style: TextStyle(fontFamily: MetaGymTheme.fontFamily),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDrawerErrorCard(MetaGymColors colors, bool isLight) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: isLight
            ? colors.error.withValues(alpha: 0.08)
            : const Color(0xFF24161A),
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
        border: Border.all(
          color: isLight
              ? colors.error.withValues(alpha: 0.35)
              : const Color(0xFF642B32),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: colors.error, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(color: colors.error, fontSize: 14, height: 1.35),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colors.primaryText,
              minimumSize: const Size(48, 44),
            ),
            onPressed: () => _load(),
            child: const Text('Thử lại'),
          ),
        ],
      ),
    );
  }

  Widget _buildDrawerSkeleton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: MetaGymSkeletonScope(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              const MetaGymSkeletonBox(
                height: 52,
                borderRadius: BorderRadius.all(
                  Radius.circular(MetaGymTheme.radiusInput),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDrawerEmptyState(MetaGymColors colors, String query) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.metricPanelBg,
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              border: Border.all(color: colors.metricPanelBorder),
            ),
            alignment: Alignment.center,
            child: MetaGymIcon(
              query.isEmpty
                  ? MetaGymIcons.emptyAiChat
                  : MetaGymIcons.stateEmptySearch,
              size: 26,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            query.isEmpty
                ? 'Bạn chưa có hội thoại AI nào.'
                : 'Không tìm thấy hội thoại.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            query.isEmpty
                ? 'Câu hỏi đầu tiên sẽ tự động lưu tại đây.'
                : 'Thử từ khóa khác hoặc xóa bộ lọc tìm kiếm.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryRow({
    required MetaGymColors colors,
    required bool isLight,
    required AiConversation item,
  }) {
    final selected = item.id == _activeConversation?.id;
    final radius = BorderRadius.circular(MetaGymTheme.radiusInput);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Material(
        key: ValueKey('ai-history-${item.id}'),
        color: selected
            ? (isLight
                  ? MetaGymTheme.brandOrange.withValues(alpha: 0.12)
                  : colors.chipActiveBg)
            : colors.metricPanelBg,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected
                ? MetaGymTheme.primary.withValues(alpha: isLight ? 0.55 : 0.60)
                : colors.metricPanelBorder,
            width: selected ? 1.15 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: MetaGymTap(
          onTap: () => _select(item),
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  if (selected) ...[
                    Container(
                      width: 3,
                      height: 20,
                      decoration: BoxDecoration(
                        color: MetaGymTheme.primary,
                        borderRadius: BorderRadius.circular(
                          MetaGymTheme.radiusFull,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected
                            ? colors.textPrimary
                            : (isLight
                                  ? colors.textPrimary
                                  : colors.textWarmMuted),
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: PopupMenuButton<String>(
                      tooltip: 'Tùy chọn hội thoại',
                      enabled: !_saving,
                      color: isLight ? colors.surface : colors.overlayGlass,
                      surfaceTintColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          MetaGymTheme.radiusInput,
                        ),
                        side: BorderSide(color: colors.overlayGlassBorder),
                      ),
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: colors.textSecondary,
                        size: 20,
                      ),
                      onSelected: (action) {
                        if (action == 'rename') {
                          unawaited(_rename(item));
                        } else {
                          unawaited(_delete(item));
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'rename',
                          child: Row(
                            children: [
                              Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: colors.textPrimary,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Đổi tên',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: colors.error,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Xóa hội thoại',
                                style: TextStyle(
                                  color: colors.error,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    final conversation =
        _activeConversation ??
        const AiConversation(
          id: '',
          title: 'Cuộc trò chuyện mới',
          createdAt: '',
          updatedAt: '',
        );
    return Scaffold(
      key: _scaffold,
      backgroundColor: MetaGymColors.of(context).canvas,
      drawer: _history(context),
      drawerEnableOpenDragGesture: false,
      onDrawerChanged: widget.onHistoryVisibilityChanged,
      body: service == null
          ? const Center(child: Text('Chưa kết nối dịch vụ AI.'))
          : AiMessagesView(
              key: ValueKey(_chatEpoch),
              service: service,
              conversation: conversation,
              coachMode: _resolveCoachHeader(context),
              bottomPadding: widget.bottomPadding,
              onCreateConversation: _startNew,
              onOpenHistory: _showHistory,
              onConversationCreated: _created,
              onActivity: () {
                unawaited(_load());
              },
              onRenameConversation: _activeConversation == null
                  ? null
                  : () => _rename(_activeConversation!),
            ),
    );
  }
}
