import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/data/coach_v2_api.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/widgets/weekly_plan_widgets.dart';

const Map<String, String> _kMealLabels = <String, String>{
  'BREAKFAST': 'Bữa sáng',
  'LUNCH': 'Bữa trưa',
  'DINNER': 'Bữa tối',
  'SNACK': 'Bữa phụ',
};

const List<String> _kMainMealOrder = <String>[
  'BREAKFAST',
  'LUNCH',
  'DINNER',
  'SNACK',
];

const Map<String, String> _kMealTabLabels = <String, String>{
  'BREAKFAST': 'Sáng',
  'LUNCH': 'Trưa',
  'DINNER': 'Tối',
  'SNACK': 'Phụ',
};

String _dayFull(int day) => day == 7 ? 'Chủ nhật' : 'Thứ ${day + 1}';

String _dayShort(int day) => day == 7 ? 'CN' : 'T${day + 1}';

String _mealAsset(String mealType) => switch (mealType) {
  'BREAKFAST' => MetaGymIcons.mealBreakfast,
  'LUNCH' => MetaGymIcons.mealLunch,
  'DINNER' => MetaGymIcons.mealDinner,
  _ => MetaGymIcons.mealSnack,
};

num _itemCalories(CoachRecord item) {
  final grams = (item['grams'] as num?) ?? 0;
  final kcalPer100 = (item['kcalPer100g'] as num?) ?? 0;
  return grams * kcalPer100 / 100;
}

enum _MealPlanRetryAction { load, save }

class MealPlansPage extends StatefulWidget {
  const MealPlansPage({
    this.memberId,
    this.memberName,
    this.editable = false,
    this.apiClient,
    this.previewMode = false,
    this.initialPlans,
    this.initialFoods,
    this.useSolidGlassFallback = false,
    this.initialWeekStart,
    this.initialDraftId,
    this.onDraftSaved,
    super.key,
  });

  final String? memberId;
  final String? memberName;
  final bool editable;
  final ApiClient? apiClient;
  final bool previewMode;
  final List<CoachRecord>? initialPlans;
  final List<CoachRecord>? initialFoods;
  final bool useSolidGlassFallback;
  final String? initialWeekStart;
  final String? initialDraftId;
  final ValueChanged<WeeklyPlanDraft>? onDraftSaved;

  @override
  State<MealPlansPage> createState() => _MealPlansPageState();
}

class _MealPlansPageState extends State<MealPlansPage> {
  final _notice = NoticeAnchor();
  final TextEditingController _title = TextEditingController();
  final TextEditingController _notes = TextEditingController();
  ApiClient? _client;
  CoachV2Api? _api;
  WeeklyPlanApi? _weeklyApi;
  bool _initialized = false;

  late String _weekStart;
  WeeklyPlanBundle? _weeklyBundle;
  String? _draftId;
  int? _draftRevision;
  String? _baselinePublishedId;
  String _initialSnapshotJson = '';
  bool _savedAtLeastOnce = false;
  bool _allowImmediatePop = false;
  String? _publishKeyDraftToken;
  String? _publishIdempotencyKey;
  String? _currentUpdateFingerprint;
  String? _currentUpdateIdempotencyKey;
  int _currentUpdateKeySeq = 0;

  List<CoachRecord> _plans = [];
  List<CoachRecord> _foods = [];
  List<CoachRecord> _items = [];
  DateTime _selectedDate = metaGymDateOnly(DateTime.now());
  MetaGymCalendarMode _calendarMode = MetaGymCalendarMode.week;
  String _selectedMeal = 'BREAKFAST';
  int get _selectedDay => _selectedDate.weekday;
  int _selectedPlanIndex = 0;
  String? _error;
  _MealPlanRetryAction? _retryAction;
  bool _busy = false;
  bool _loaded = false;
  bool _editingCurrent = false;

  bool get _isWeeklyCoachMode =>
      widget.editable &&
      widget.memberId != null &&
      !widget.previewMode &&
      widget.initialPlans == null &&
      _weeklyApi != null;

  String get _cacheUserId =>
      optionalProvider<SessionController>(context)?.user?.id ?? 'coach';

  Map<String, dynamic> _snapshotPayload() {
    final cleanNotes = _notes.text.trim();
    return {
      'title': _effectiveTitle,
      'notes': cleanNotes.isEmpty ? null : cleanNotes,
      'items': [
        for (final item in _items)
          {
            'day': item['day'],
            'meal': item['meal'],
            'foodId': item['foodId'],
            'grams': item['grams'],
          },
      ],
    };
  }

  bool get _isDirty =>
      _loaded &&
      _initialSnapshotJson.isNotEmpty &&
      jsonEncode(_snapshotPayload()) != _initialSnapshotJson;

  String get _path => '/coach/meal-plans/${widget.memberId}';

  String? _extractNotes(CoachRecord plan) {
    final direct = plan['notes'];
    if (direct is String && direct.trim().isNotEmpty) {
      return direct.trim();
    }
    final content = plan['content'];
    if (content is! String) return null;
    const start = '[NGUYÊN TẮC ĂN UỐNG]\n';
    const end = '\n[CHI TIẾT THỰC ĐƠN]\n';
    if (!content.startsWith(start)) return null;
    final endIdx = content.indexOf(end, start.length);
    final raw = endIdx < 0
        ? (start.length >= content.length
              ? ''
              : content.substring(start.length))
        : content.substring(start.length, endIdx);
    return raw.trim().isEmpty ? null : raw.trim();
  }

  @override
  void initState() {
    super.initState();
    _weekStart =
        widget.initialWeekStart ?? WeeklyPlanDates.resolveCurrentWeekStart();
    _draftId = widget.initialDraftId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _client = widget.apiClient ?? optionalProvider<ApiClient>(context);
    if (_client != null) {
      _api = CoachV2Api(_client!);
      _weeklyApi = WeeklyPlanApi(_client!);
    }

    if (widget.initialPlans != null) {
      _applyPlans(widget.initialPlans!, widget.initialFoods ?? const []);
      return;
    }

    if (widget.previewMode || _api == null) {
      if (widget.previewMode) {
        _applyPlans(_demoPlans(), _demoFoods());
      } else {
        setState(() {
          _loaded = true;
          _error = 'Chế độ xem cần kết nối máy chủ.';
        });
      }
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run(_load, retryAction: _MealPlanRetryAction.load);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  List<CoachRecord> _demoFoods() => const [
    {'id': 'f-1', 'name': 'Yến mạch nguyên hạt + Sữa', 'kcalPer100g': 100},
    {'id': 'f-2', 'name': 'Ức gà áp chảo', 'kcalPer100g': 165},
    {'id': 'f-3', 'name': 'Cá hồi phi lê + Khoai lang', 'kcalPer100g': 224},
    {'id': 'f-4', 'name': 'Sữa chua Hy Lạp không đường', 'kcalPer100g': 90},
  ];

  List<CoachRecord> _demoPlans() => [
    {
      'id': 'mp-demo-1',
      'title': 'Thực đơn Tăng cơ giảm mỡ · Tuần 4',
      'notes':
          '• Uống tối thiểu 2,5 lít nước mỗi ngày · Cân thực phẩm trước khi nấu.\n'
          '• Bổ sung Whey Isolate trong vòng 45 phút sau buổi tập.',
      'status': 'ACTIVE',
      'items': [
        {
          'day': 1,
          'meal': 'BREAKFAST',
          'foodId': 'f-1',
          'foodName': 'Yến mạch nguyên hạt + Sữa tách béo',
          'kcalPer100g': 160,
          'grams': 200,
        },
        {
          'day': 1,
          'meal': 'LUNCH',
          'foodId': 'f-2',
          'foodName': 'Ức gà áp chảo',
          'kcalPer100g': 165,
          'grams': 200,
        },
        {
          'day': 1,
          'meal': 'DINNER',
          'foodId': 'f-3',
          'foodName': 'Cá hồi phi lê nướng + Khoai lang',
          'kcalPer100g': 224,
          'grams': 380,
        },
        {
          'day': 2,
          'meal': 'BREAKFAST',
          'foodId': 'f-4',
          'foodName': 'Bánh mì nguyên cám + Trứng ốp la',
          'kcalPer100g': 230,
          'grams': 220,
        },
      ],
    },
  ];

  void _applyPlans(List<CoachRecord> plans, List<CoachRecord> foods) {
    final validPlans = plans.where((plan) => plan['id'] != null).toList();
    setState(() {
      _plans = validPlans;
      _foods = foods;
      _selectedPlanIndex = 0;
      if (widget.editable && plans.isNotEmpty) {
        _title.text = plans.first['title'] as String? ?? '';
        _notes.text = _extractNotes(plans.first) ?? '';
        _items = (plans.first['items'] as List? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } else if (!widget.editable && validPlans.isNotEmpty) {
        final activeIdx = validPlans.indexWhere((p) => p['status'] == 'ACTIVE');
        _selectedPlanIndex = activeIdx >= 0 ? activeIdx : 0;
      }
      _resetSelection(
        widget.editable
            ? _items
            : validPlans.isEmpty
            ? const []
            : _planItems(validPlans[_selectedPlanIndex]),
      );
      _loaded = true;
    });
  }

  List<CoachRecord> _planItems(CoachRecord plan) =>
      (plan['items'] as List? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  DateTime _dateForWeekday(int weekday) {
    if (_isWeeklyCoachMode || widget.initialWeekStart != null) {
      final monday = DateTime.parse('${_weekStart}T00:00:00');
      return monday.add(Duration(days: weekday - 1));
    }
    final base = metaGymDateOnly(_selectedDate);
    final monday = base.subtract(Duration(days: base.weekday - 1));
    return monday.add(Duration(days: weekday - 1));
  }

  String _firstMealFor(List<CoachRecord> items, int day) {
    for (final meal in _kMainMealOrder) {
      if (items.any((item) => item['day'] == day && item['meal'] == meal)) {
        return meal;
      }
    }
    return 'BREAKFAST';
  }

  void _resetSelection(List<CoachRecord> items) {
    final today = metaGymDateOnly(DateTime.now());
    final weekMonday = (_isWeeklyCoachMode || widget.initialWeekStart != null)
        ? DateTime.parse('${_weekStart}T00:00:00')
        : null;
    _selectedDate = weekMonday ?? today;
    final hasPreferredDay = weekMonday != null
        ? (today.isAtSameMomentAs(weekMonday) ||
                  (today.isAfter(weekMonday) &&
                      today.isBefore(
                        weekMonday.add(const Duration(days: 7)),
                      ))) &&
              items.any((item) => item['day'] == today.weekday)
        : items.any((item) => item['day'] == today.weekday);
    if (hasPreferredDay) {
      _selectedDate = today;
    } else {
      final days = items.map((item) => item['day']).whereType<int>().toList()
        ..sort();
      if (days.isNotEmpty) _selectedDate = _dateForWeekday(days.first);
    }
    _selectedMeal = _firstMealFor(items, _selectedDate.weekday);
  }

  String get _effectiveTitle {
    final typed = _title.text.trim();
    if (typed.isNotEmpty) return typed;
    final name = widget.memberName?.trim();
    return name != null && name.isNotEmpty
        ? 'Thực đơn $name'
        : 'Thực đơn 7 ngày';
  }

  Future<void> _run(
    Future<void> Function() operation, {
    _MealPlanRetryAction? retryAction,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _retryAction = null;
    });
    try {
      await operation();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _retryAction ??= retryAction;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Không xử lý được thực đơn.';
          _retryAction ??= retryAction;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retry() {
    switch (_retryAction) {
      case _MealPlanRetryAction.save:
        return _save();
      case _MealPlanRetryAction.load:
        return _run(_load, retryAction: _MealPlanRetryAction.load);
      case null:
        return Future<void>.value();
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (_api == null) return;
    final memberId = widget.memberId;
    if (_isWeeklyCoachMode && memberId != null) {
      await _loadWeekly(memberId, forceRefresh: forceRefresh);
      return;
    }
    final plans = memberId == null
        ? await _api!.list('/meal-plans/me')
        : [await _api!.get(_path)];
    final foods = widget.editable
        ? await _api!.list('/nutrition-foods')
        : <CoachRecord>[];
    if (!mounted) return;
    _applyPlans(plans, foods);
  }

  Future<void> _loadWeekly(String memberId, {bool forceRefresh = false}) async {
    final weeklyApi = _weeklyApi!;
    final foodsFuture = _foods.isNotEmpty
        ? Future<List<CoachRecord>>.value(_foods)
        : _api!.list('/nutrition-foods');

    if (widget.initialDraftId != null &&
        _weeklyBundle == null &&
        _draftId == widget.initialDraftId) {
      try {
        final loaded = await weeklyApi.getDraft(widget.initialDraftId!);
        _weekStart = loaded.draft.weekStart;
      } catch (_) {}
    }

    final userId = _cacheUserId;
    final cacheKey = WeeklyPlanCacheKey(
      userId: userId,
      memberId: memberId,
      kind: WeeklyPlanKind.nutrition,
      weekStart: _weekStart,
    );
    final requestToken = WeeklyPlanCache.instance.beginRequest(
      cacheKey.scopeKey,
    );
    if (!forceRefresh) {
      final cached = WeeklyPlanCache.instance.getBundle(cacheKey);
      if (cached != null && mounted && _foods.isNotEmpty) {
        _applyWeeklyBundle(cached, _foods);
      }
    }

    final bundleFuture = weeklyApi.getBundle(
      memberId: memberId,
      kind: WeeklyPlanKind.nutrition,
      weekStart: _weekStart,
    );
    final foods = await foodsFuture;
    final bundle = await bundleFuture;
    if (!WeeklyPlanCache.instance.isLatestRequest(
      cacheKey.scopeKey,
      requestToken,
    )) {
      return;
    }
    WeeklyPlanCache.instance.putBundleIfLatest(cacheKey, requestToken, bundle);
    if (!mounted) return;
    _applyWeeklyBundle(bundle, foods);
  }

  void _applyWeeklyBundle(WeeklyPlanBundle bundle, List<CoachRecord> foods) {
    final draft = bundle.draft;
    final pub = bundle.publishedRaw;
    final sourceItems = draft != null
        ? draft.nutritionItems
        : ((pub?['items'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList());
    final title = draft != null
        ? draft.title
        : (pub?['title']?.toString() ?? '');
    final notes = draft != null
        ? draft.nutritionNotes
        : (pub != null ? (_extractNotes(pub) ?? '') : '');
    setState(() {
      _weeklyBundle = bundle;
      _editingCurrent = false;
      _foods = foods;
      _draftId = draft?.id;
      _draftRevision = draft?.revision;
      _baselinePublishedId = pub?['id']?.toString();
      _title.text = title;
      _notes.text = notes;
      _items = sourceItems;
      _resetSelection(_items);
      _loaded = true;
      _initialSnapshotJson = jsonEncode(_snapshotPayload());
    });
  }

  void _onWeekChanged(String nextWeekStart) {
    if (nextWeekStart == _weekStart) return;
    setState(() {
      _weekStart = nextWeekStart;
      _selectedDate = DateTime.parse(nextWeekStart);
      _weeklyBundle = null;
      _editingCurrent = false;
      _draftId = null;
      _draftRevision = null;
      _baselinePublishedId = null;
      _items = [];
      _title.text = '';
      _notes.text = '';
      _initialSnapshotJson = '';
      _error = null;
    });
    _run(() => _load(), retryAction: _MealPlanRetryAction.load);
  }

  Future<void> _add() async {
    var day = _selectedDay;
    var meal = _selectedMeal;
    CoachRecord? food = _foods.isNotEmpty ? _foods.first : null;
    int? grams;
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;

    final item = await showModalBottomSheet<CoachRecord>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isLight ? colors.surface : colors.overlayGlass,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(MetaGymTheme.radiusGlassDock),
        ),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) {
          final kcalPer100 = (food?['kcalPer100g'] as num?) ?? 0;
          final estimatedKcal = grams == null
              ? null
              : (grams! * kcalPer100 / 100).round();

          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                MediaQuery.viewInsetsOf(context).bottom + 18,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Thêm món vào thực đơn',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      MetaGymCircleIconButton(
                        svgAsset: MetaGymIcons.commonClose,
                        icon: Icons.close_rounded,
                        tooltip: 'Đóng',
                        onTap: () => Navigator.pop(sheetContext),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: day,
                          isExpanded: true,
                          dropdownColor: isLight
                              ? colors.surface
                              : colors.overlayGlass,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                          decoration: _fieldDecoration(colors, 'Ngày'),
                          items: [
                            for (var i = 1; i <= 7; i++)
                              DropdownMenuItem(
                                value: i,
                                child: Text(
                                  _dayFull(i),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              update(() => day = value ?? day),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: meal,
                          isExpanded: true,
                          dropdownColor: isLight
                              ? colors.surface
                              : colors.overlayGlass,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                          decoration: _fieldDecoration(colors, 'Bữa ăn'),
                          items: [
                            for (final entry in _kMealLabels.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  entry.value,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              update(() => meal = value ?? meal),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: food?['id'] as String?,
                    isExpanded: true,
                    dropdownColor: isLight
                        ? colors.surface
                        : colors.overlayGlass,
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                    decoration: _fieldDecoration(colors, 'Thực phẩm (Catalog)'),
                    items: [
                      for (final entry in _foods)
                        DropdownMenuItem(
                          value: entry['id'] as String,
                          child: Text(
                            '${entry['name']} (${entry['kcalPer100g']} kcal/100g)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => update(
                      () =>
                          food = _foods.firstWhere((row) => row['id'] == value),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                    decoration: _fieldDecoration(
                      colors,
                      'Khối lượng (gram)',
                      suffixText: estimatedKcal == null
                          ? null
                          : '~$estimatedKcal kcal',
                    ),
                    keyboardType: TextInputType.number,
                    onChanged: (value) =>
                        update(() => grams = int.tryParse(value.trim())),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: CoachingSecondaryButton(
                          label: 'Đóng',
                          onPressed: () => Navigator.pop(sheetContext),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: MetaGymTheme.brandOrangeAccessible,
                            foregroundColor: MetaGymTheme.onPrimary,
                            minimumSize: const Size(88, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                MetaGymTheme.radiusInput,
                              ),
                            ),
                          ),
                          onPressed:
                              food == null ||
                                  grams == null ||
                                  grams! < 1 ||
                                  grams! > 10000
                              ? null
                              : () => Navigator.pop(
                                  sheetContext,
                                  <String, dynamic>{
                                    'day': day,
                                    'meal': meal,
                                    'foodId': food!['id'],
                                    'foodName': food!['name'],
                                    'kcalPer100g': food!['kcalPer100g'],
                                    'grams': grams,
                                  },
                                ),
                          child: const Text(
                            'Thêm món',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && item != null) {
      setState(() {
        _items.add(item);
        final itemDay = item['day'] as int?;
        if (itemDay != null && itemDay >= 1 && itemDay <= 7) {
          _selectedDate = _dateForWeekday(itemDay);
        }
        final itemMeal = item['meal'] as String?;
        if (itemMeal != null) _selectedMeal = itemMeal;
      });
    }
  }

  InputDecoration _fieldDecoration(
    MetaGymColors colors,
    String label, {
    String? suffixText,
  }) => InputDecoration(
    labelText: label,
    suffixText: suffixText,
    suffixStyle: const TextStyle(
      color: MetaGymTheme.brandOrange,
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
    ),
    labelStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
    filled: true,
    fillColor: colors.metricPanelBg,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
      borderSide: const BorderSide(color: MetaGymTheme.brandOrange, width: 1.5),
    ),
  );

  Future<void> _save() async {
    if (_isWeeklyCoachMode) {
      await _run(
        () => _saveWeeklyDraftInternal(showToast: true),
        retryAction: _MealPlanRetryAction.save,
      );
      return;
    }
    await _run(() async {
      if (widget.previewMode || _api == null) {
        if (mounted) {
          showCoachingSnackBar(
            context,
            'Đã lưu Thực đơn 7 ngày (bản xem trước).',
          );
        }
        return;
      }
    }, retryAction: _MealPlanRetryAction.save);
  }

  Future<WeeklyPlanSaveResult?> _saveWeeklyDraftInternal({
    bool showToast = false,
  }) async {
    final weeklyApi = _weeklyApi;
    final memberId = widget.memberId;
    if (weeklyApi == null || memberId == null) return null;
    final payload = _snapshotPayload();
    try {
      final result = await weeklyApi.saveDraft(
        memberId: memberId,
        kind: WeeklyPlanKind.nutrition,
        weekStart: _weekStart,
        payload: payload,
        expectedDraftId: _draftId,
        expectedRevision: _draftRevision,
        baselinePublishedId: _baselinePublishedId,
      );
      _draftId = result.draft.id;
      _draftRevision = result.draft.revision;
      _savedAtLeastOnce = true;
      _initialSnapshotJson = jsonEncode(payload);
      WeeklyPlanCache.instance.invalidateMemberKind(
        userId: _cacheUserId,
        memberId: memberId,
        kind: WeeklyPlanKind.nutrition,
      );
      widget.onDraftSaved?.call(result.draft);
      await _loadWeekly(memberId, forceRefresh: true);
      if (mounted && showToast) {
        showCoachingSnackBar(
          context,
          'Đã lưu bản nháp thực đơn. Học viên chưa nhìn thấy bản này.',
        );
      }
      return result;
    } on ApiException catch (error) {
      if (error.statusCode == 409 ||
          error.code == 'DRAFT_CONFLICT' ||
          error.code == 'DRAFT_ALREADY_EXISTS') {
        throw ApiException(
          kind: error.kind,
          statusCode: error.statusCode,
          code: error.code,
          message: 'Bản nháp vừa được cập nhật ở nơi khác hoặc đã chuyển trạng thái. Vui lòng tải lại tuần này.',
        );
      }
      rethrow;
    }
  }

  Future<void> _copyPreviousWeek() => _run(() async {
    final weeklyApi = _weeklyApi;
    final memberId = widget.memberId;
    if (weeklyApi == null || memberId == null) return;
    final bundle = _weeklyBundle;
    if (bundle?.draft != null) {
      final colors = MetaGymColors.of(context);
      final isLight = Theme.of(context).brightness == Brightness.light;
      final useSolid =
          isLight ||
          widget.useSolidGlassFallback ||
          MetaGymTheme.isBlurReducedOf(context);
      final confirmed = await MetaGymNavigation.showDialogOnce<bool>(
        context: context,
        barrierColor: colors.scrim,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: useSolid ? colors.surface : colors.overlayGlass,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
            side: BorderSide(
              color: useSolid ? colors.border : colors.overlayGlassBorder,
              width: 1.1,
            ),
          ),
          title: Text(
            'Thay bản nháp tuần này?',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'Tuần này đã có bản nháp đang soạn. Sao chép từ tuần trước sẽ thay thế bản nháp hiện tại.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              style: TextButton.styleFrom(
                foregroundColor: colors.textSecondary,
                minimumSize: const Size(48, 48),
              ),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrangeAccessible,
                foregroundColor: MetaGymTheme.onPrimary,
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                ),
              ),
              child: const Text('Sao chép thay thế'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final draft = bundle?.draft;
    final publishedId = bundle?.publishedRaw?['id']?.toString();
    await weeklyApi.copyPreviousWeek(
      memberId: memberId,
      kind: WeeklyPlanKind.nutrition,
      weekStart: _weekStart,
      expectedDraftId: draft?.id,
      expectedRevision: draft?.revision,
      baselinePublishedId: publishedId,
      replaceExisting: draft != null,
    );
    _savedAtLeastOnce = true;
    WeeklyPlanCache.instance.invalidateMemberKind(
      userId: _cacheUserId,
      memberId: memberId,
      kind: WeeklyPlanKind.nutrition,
    );
    await _loadWeekly(memberId, forceRefresh: true);
    if (mounted) {
      showCoachingSnackBar(
        context,
        'Đã sao chép thực đơn tuần trước vào bản nháp.',
      );
    }
  });

  void _editPublished() {
    if (_busy || _draftId != null || _baselinePublishedId == null) return;
    setState(() => _editingCurrent = true);
  }

  Future<void> _previewAndSendWeekly() async {
    final weeklyApi = _weeklyApi;
    final memberId = widget.memberId;
    if (_busy || weeklyApi == null || memberId == null) return;
    if (_editingCurrent) {
      final changes = {
        'kind': WeeklyPlanKind.nutrition.wire,
        'weekStart': _weekStart,
        'baselinePublishedId': _baselinePublishedId,
        'payload': _snapshotPayload(),
      };
      await _run(() async {
        final preview = await weeklyApi.previewCurrent(memberId, changes);
        if (!mounted) return;
        setState(() => _busy = false);
        final confirmed = await showWeeklyPlanPreviewSheet(
          context,
          preview: preview,
          updating: true,
          useSolidGlassFallback: widget.useSolidGlassFallback,
        );
        if (!mounted || confirmed != true) return;
        final fingerprint = jsonEncode(changes);
        if (_currentUpdateFingerprint != fingerprint ||
            _currentUpdateIdempotencyKey == null) {
          _currentUpdateFingerprint = fingerprint;
          _currentUpdateIdempotencyKey =
              'update-${DateTime.now().microsecondsSinceEpoch}-${++_currentUpdateKeySeq}';
        }
        setState(() => _busy = true);
        try {
          await weeklyApi.updateCurrent(
            memberId,
            changes,
            idempotencyKey: _currentUpdateIdempotencyKey,
          );
        } on ApiException catch (e) {
          if (e.statusCode == 409 && e.code == 'IDEMPOTENCY_KEY_CONFLICT') {
            _currentUpdateFingerprint = null;
            _currentUpdateIdempotencyKey = null;
          }
          rethrow;
        }
        _currentUpdateFingerprint = null;
        _currentUpdateIdempotencyKey = null;
        if (!mounted) return;
        _savedAtLeastOnce = true;
        WeeklyPlanCache.instance.invalidateMemberKind(
          userId: _cacheUserId,
          memberId: memberId,
          kind: WeeklyPlanKind.nutrition,
        );
        await _loadWeekly(memberId, forceRefresh: true);
        if (mounted) {
          showCoachingSnackBar(context, 'Đã cập nhật thực đơn cho học viên.');
        }
      });
      return;
    }
    if (_draftId == null || _isDirty) {
      await _run(
        () => _saveWeeklyDraftInternal(showToast: false),
        retryAction: _MealPlanRetryAction.save,
      );
      if (!mounted || _error != null || _draftId == null) return;
    }
    WeeklyPlanPreview? preview;
    await _run(() async {
      preview = await weeklyApi.previewDraft(_draftId!);
    });
    if (!mounted || preview == null) return;
    final confirmed = await showWeeklyPlanPreviewSheet(
      context,
      preview: preview!,
      useSolidGlassFallback: widget.useSolidGlassFallback,
    );
    if (confirmed != true || !mounted) {
      if (mounted) {
        showCoachingSnackBar(
          context,
          'Đã giữ bản nháp, học viên chưa nhìn thấy bản này.',
        );
      }
      return;
    }
    final token = '${_draftId!}:${_draftRevision ?? 0}';
    if (_publishKeyDraftToken != token || _publishIdempotencyKey == null) {
      _publishKeyDraftToken = token;
      _publishIdempotencyKey =
          'pub-${_draftId!}-${_draftRevision ?? 0}-${DateTime.now().microsecondsSinceEpoch}';
    }
    await _run(() async {
      await weeklyApi.publishDraft(
        draftId: _draftId!,
        expectedRevision: _draftRevision,
        idempotencyKey: _publishIdempotencyKey!,
      );
      _publishKeyDraftToken = null;
      _publishIdempotencyKey = null;
      _savedAtLeastOnce = true;
      WeeklyPlanCache.instance.invalidateMemberKind(
        userId: _cacheUserId,
        memberId: memberId,
        kind: WeeklyPlanKind.nutrition,
      );
      await _loadWeekly(memberId, forceRefresh: true);
      if (mounted) {
        showCoachingSnackBar(
          context,
          'Đã gửi thực đơn tuần ${WeeklyPlanDates.formatRangeVi(_weekStart)} cho học viên.',
        );
      }
    });
  }

  Future<void> _editGrams(int originalIndex) async {
    final current = _items[originalIndex];
    var nextGrams = (current['grams'] as num?)?.toInt();
    final kcalPer100 = (current['kcalPer100g'] as num?)?.toDouble() ?? 0;
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final confirmedGrams = await showDialog<int>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final estKcal = nextGrams == null
              ? null
              : (nextGrams! * kcalPer100 / 100).round();
          return AlertDialog(
            backgroundColor: isLight ? colors.surface : colors.overlayGlass,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
              side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
            ),
            title: Text(
              current['foodName']?.toString() ?? 'Sửa khẩu phần',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: TextFormField(
              key: const Key('meal-inline-grams-input'),
              initialValue: nextGrams?.toString() ?? '',
              autofocus: true,
              keyboardType: TextInputType.number,
              style: TextStyle(
                color: colors.textPrimary,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
              decoration: _fieldDecoration(
                colors,
                'Khối lượng (gram)',
                suffixText: estKcal == null ? null : '~$estKcal kcal',
              ),
              onChanged: (val) =>
                  setDialogState(() => nextGrams = int.tryParse(val.trim())),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                style: TextButton.styleFrom(
                  foregroundColor: colors.textSecondary,
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('Hủy'),
              ),
              FilledButton(
                key: const Key('meal-inline-grams-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: MetaGymTheme.brandOrangeAccessible,
                  foregroundColor: MetaGymTheme.onPrimary,
                  minimumSize: const Size(64, 48),
                ),
                onPressed:
                    nextGrams == null || nextGrams! < 1 || nextGrams! > 10000
                    ? null
                    : () => Navigator.pop(dialogCtx, nextGrams),
                child: const Text('Cập nhật'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmedGrams == null || !mounted) return;
    setState(() {
      _items[originalIndex] = {
        ..._items[originalIndex],
        'grams': confirmedGrams,
      };
    });
  }

  Future<void> _handlePopAttempt(bool didPop) async {
    if (didPop || _busy) return;
    if (!_isWeeklyCoachMode || !_isDirty) {
      _allowImmediatePop = true;
      if (mounted) {
        Navigator.of(context).pop(_savedAtLeastOnce ? 'saved' : null);
      }
      return;
    }
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final useSolid =
        isLight ||
        widget.useSolidGlassFallback ||
        MetaGymTheme.isBlurReducedOf(context);
    final leave = await MetaGymNavigation.showDialogOnce<bool>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: useSolid ? colors.surface : colors.overlayGlass,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
          side: BorderSide(
            color: useSolid ? colors.border : colors.overlayGlassBorder,
            width: 1.1,
          ),
        ),
        title: Text(
          'Chưa lưu thay đổi?',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          'Bạn có chỉnh sửa thực đơn chưa lưu. Rời đi sẽ bỏ các thay đổi mới vừa nhập.',
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(48, 48),
            ),
            child: const Text('Ở lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              ),
            ),
            child: const Text('Rời đi'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      _allowImmediatePop = true;
      Navigator.of(context).pop(_savedAtLeastOnce ? 'saved' : null);
    }
  }

  Future<void> _editNotes() async {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    var draftText = _notes.text;
    var draftTitle = _title.text.trim().isEmpty ? _effectiveTitle : _title.text;

    final updated = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isLight ? colors.surface : colors.overlayGlass,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(MetaGymTheme.radiusGlassDock),
        ),
      ),
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            MediaQuery.viewInsetsOf(sheetCtx).bottom + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Thông tin & Ghi chú thực đơn',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  MetaGymCircleIconButton(
                    svgAsset: MetaGymIcons.commonClose,
                    icon: Icons.close_rounded,
                    tooltip: 'Đóng',
                    onTap: () => Navigator.pop(sheetCtx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('meal-title-input'),
                initialValue: draftTitle,
                onChanged: (value) => draftTitle = value,
                maxLength: 150,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _fieldDecoration(colors, 'Tên thực đơn'),
              ),
              const SizedBox(height: 4),
              Text(
                'Nguyên tắc & Ghi chú ăn uống',
                style: TextStyle(
                  color: colors.textWarmMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('meal-notes-input'),
                initialValue: draftText,
                onChanged: (value) => draftText = value,
                maxLines: 5,
                maxLength: 4000,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  height: 1.45,
                ),
                decoration: _fieldDecoration(
                  colors,
                  'Hướng dẫn lượng nước, gia vị, sau tập…',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: CoachingSecondaryButton(
                      label: 'Hủy',
                      onPressed: () => Navigator.pop(sheetCtx),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('meal-save-notes-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: MetaGymTheme.brandOrangeAccessible,
                        foregroundColor: MetaGymTheme.onPrimary,
                        minimumSize: const Size(88, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            MetaGymTheme.radiusInput,
                          ),
                        ),
                      ),
                      onPressed: () =>
                          Navigator.pop(sheetCtx, draftText.trim()),
                      child: const Text(
                        'Áp dụng ghi chú',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (updated == null || !mounted) return;
    setState(() {
      _notes.text = updated;
      if (draftTitle.trim().isNotEmpty) _title.text = draftTitle.trim();
    });
    if (!_editingCurrent) await _save();
  }

  Widget _buildPrinciplesCard(
    MetaGymColors colors, {
    required String? notes,
    required bool editable,
  }) {
    final clean = notes?.trim() ?? '';
    return MetaGymGlassCard(
      solid: widget.useSolidGlassFallback,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MetaGymIcon(
                MetaGymIcons.nutritionWater,
                size: 18,
                color: colors.info,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Nguyên tắc & Ghi chú ăn uống',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (editable)
                MetaGymTap(
                  key: const Key('meal-card-edit-notes-btn'),
                  onTap: _busy ? null : _editNotes,
                  borderRadius: BorderRadius.circular(10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      child: Text(
                        'Sửa ghi chú ›',
                        style: TextStyle(
                          color: colors.primaryText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            clean.isNotEmpty ? clean : 'Chưa có ghi chú riêng (lượng nước, cách chế biến, lưu ý dị ứng…).',
            style: TextStyle(
              color: clean.isNotEmpty
                  ? colors.textWarmMuted
                  : colors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  String _details(CoachRecord item) {
    final kcalPer100 = (item['kcalPer100g'] as num?) ?? 0;
    final calories = _itemCalories(item).round();
    return '${item['grams']} g · $kcalPer100 kcal/100g · $calories kcal';
  }

  Widget _buildHeader(BuildContext context, MetaGymColors colors) {
    final canPop = Navigator.of(context).canPop();
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
      child: Row(
        children: [
          if (canPop) ...[
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonBack,
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Quay lại',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Row(
              children: [
                MetaGymIcon(
                  MetaGymIcons.nutritionCoachPlan,
                  size: 20,
                  color: colors.success,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.editable ? 'Thiết kế thực đơn' : 'Thực đơn 7 ngày',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.editable) ...[
            const SizedBox(width: 8),
            MetaGymCircleIconButton(
              key: const Key('meal-edit-notes-btn'),
              svgAsset: MetaGymIcons.nutritionWater,
              icon: Icons.sticky_note_2_outlined,
              tooltip: 'Nguyên tắc & Ghi chú ăn uống',
              onTap: _busy ? null : _editNotes,
            ),
            const SizedBox(width: 8),
            MetaGymCircleIconButton(
              key: const Key('meal-plan-header-add'),
              svgAsset: MetaGymIcons.commonAdd,
              icon: Icons.add_rounded,
              tooltip: 'Thêm món ăn',
              onTap: _busy || _foods.isEmpty || _items.length >= 210
                  ? null
                  : _add,
            ),
          ],
          if (widget.memberId == null) ...[
            const SizedBox(width: 8),
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonRefresh,
              icon: Icons.refresh_rounded,
              tooltip: 'Tải lại',
              onTap: _busy || widget.previewMode || _api == null
                  ? null
                  : () => _run(_load, retryAction: _MealPlanRetryAction.load),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final media = MediaQuery.paddingOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final hasDock = _loaded && widget.editable;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: PopScope<Object?>(
        canPop: _allowImmediatePop,
        onPopInvokedWithResult: (didPop, _) => _handlePopAttempt(didPop),
        child: Scaffold(
          backgroundColor: colors.canvas,
          body: Stack(
            fit: StackFit.expand,
            children: [
              MetaGymBackground(useSolidFallback: widget.useSolidGlassFallback),
              SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    _buildHeader(context, colors),
                    Expanded(
                      child: RefreshIndicator(
                        color: MetaGymTheme.primary,
                        backgroundColor: colors.overlayGlass,
                        onRefresh: widget.previewMode || _api == null
                            ? () async {}
                            : () => _run(
                                _load,
                                retryAction: _MealPlanRetryAction.load,
                              ),
                        child: ListView(
                          key: _isWeeklyCoachMode ? ValueKey(_weekStart) : null,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            gutter,
                            4,
                            gutter,
                            hasDock ? 24 : media.bottom + 36,
                          ),
                          children: [
                            if (!_loaded && _busy)
                              MetaGymCalendarPageSkeleton(
                                solid: widget.useSolidGlassFallback,
                              )
                            else if (_busy)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: LinearProgressIndicator(
                                  color: MetaGymTheme.primary,
                                  backgroundColor: colors.metricPanelBg,
                                ),
                              ),
                            if (_error != null) ...[
                              CoachingErrorBanner(message: _error!),
                              if (_api != null &&
                                  !widget.previewMode &&
                                  _retryAction != null) ...[
                                const SizedBox(height: 8),
                                CoachingSecondaryButton(
                                  label: 'Thử lại',
                                  onPressed: _busy ? null : _retry,
                                  expand: true,
                                ),
                                const SizedBox(height: 12),
                              ],
                            ],
                            if (_isWeeklyCoachMode) ...[
                              if (!_editingCurrent &&
                                  _weeklyBundle != null &&
                                  _draftId == null &&
                                  !_isDirty) ...[
                                WeeklyPlanOverviewSection(
                                  bundle: _weeklyBundle!,
                                  busy: _busy,
                                  onCreateManual: _add,
                                  onCopyPreviousWeek: _copyPreviousWeek,
                                  onOpenDraft: () {},
                                  onEditPublished: _editPublished,
                                  onPreviewAndSend: _previewAndSendWeekly,
                                ),
                                const SizedBox(height: 12),
                              ],
                            ],
                            if ((_loaded || _isWeeklyCoachMode) &&
                                widget.editable)
                              ..._buildCoachEditableBody(colors, isLight)
                            else if (_loaded)
                              ..._buildMemberViewBody(colors, isLight),
                          ],
                        ),
                      ),
                    ),
                    _notice.slot(),
                    if (hasDock)
                      Container(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          10,
                          gutter,
                          media.bottom + 14,
                        ),
                        decoration: BoxDecoration(
                          color: colors.canvas,
                          border: Border(top: BorderSide(color: colors.border)),
                        ),
                        child: _isWeeklyCoachMode
                            ? Row(
                                children: [
                                  if (!_editingCurrent) ...[
                                    Expanded(
                                      child: CoachingSecondaryButton(
                                        key: const Key('meal-save-draft-btn'),
                                        label: 'Lưu bản nháp',
                                        onPressed: _busy ? null : _save,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                  ],
                                  Expanded(
                                    child: CoachingPrimaryButton(
                                      key: const Key('meal-preview-send-btn'),
                                      label: _editingCurrent
                                          ? 'Xem trước & cập nhật'
                                          : 'Xem trước & gửi',
                                      loading: _busy,
                                      onPressed: _busy
                                          ? null
                                          : _previewAndSendWeekly,
                                    ),
                                  ),
                                ],
                              )
                            : CoachingPrimaryButton(
                                label: 'Lưu thực đơn',
                                icon: Icons.check_rounded,
                                loading: _busy,
                                onPressed: _busy ? null : _save,
                              ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildCoachEditableBody(MetaGymColors colors, bool isLight) {
    return [
      if (_foods.isEmpty && _loaded)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'Danh mục chưa có thực phẩm đang sử dụng.',
            style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
          ),
        ),
      if (_loaded) ...[
        if (_isWeeklyCoachMode &&
            (_editingCurrent || _draftId != null || _isDirty))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _editingCurrent
                  ? 'Chỉnh sửa thực đơn · $_effectiveTitle'
                  : 'Đang soạn · $_effectiveTitle',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        _buildPrinciplesCard(colors, notes: _notes.text, editable: true),
        ..._buildDaySelectorAndMeals(
          colors: colors,
          isLight: isLight,
          items: _items,
          editable: true,
        ),
      ],
    ];
  }

  List<Widget> _buildMemberViewBody(MetaGymColors colors, bool isLight) {
    if (_plans.isEmpty) {
      return [
        MetaGymGlassCard(
          solid: widget.useSolidGlassFallback,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MetaGymIcon(
                MetaGymIcons.emptyNutrition,
                size: 28,
                color: colors.reflection,
              ),
              const SizedBox(height: 10),
              Text(
                'Chưa có thực đơn từ Coach.',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Khi Coach thiết kế thực đơn 7 ngày cho bạn, chi tiết từng bữa ăn và lượng calo sẽ hiển thị tại đây.',
                style: TextStyle(
                  color: colors.textWarmMuted,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ];
    }

    final safeIdx = _selectedPlanIndex.clamp(0, _plans.length - 1);
    final selectedPlan = _plans[safeIdx];
    final isCurrent = selectedPlan['status'] == 'ACTIVE';
    final planItems = (selectedPlan['items'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final activeDaysCount = {for (final item in planItems) item['day'] as int?}
        .whereType<int>()
        .length;
    final totalKcal = planItems.fold<num>(
      0,
      (s, item) => s + _itemCalories(item),
    );
    final avgKcal = activeDaysCount == 0
        ? 0
        : (totalKcal / activeDaysCount).round();
    final mealSlotCount = {
      for (final item in planItems) '${item['day']}-${item['meal']}',
    }.length;

    return [
      if (_plans.length > 1) ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _plans.length; i++)
              _MealDayChip(
                label: _plans[i]['title'] as String? ?? 'Thực đơn ${i + 1}',
                selected: safeIdx == i,
                onTap: () => setState(() {
                  _selectedPlanIndex = i;
                  _resetSelection(_planItems(_plans[i]));
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      MetaGymHeroGlassCard(
        useSolidFallback: widget.useSolidGlassFallback,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MetaGymIcon(
                        MetaGymIcons.nutritionCoachPlan,
                        size: 18,
                        color: colors.success,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: CoachingPill(
                          label: isCurrent ? 'Đang áp dụng' : 'Lịch sử',
                          tone: isCurrent
                              ? CoachingPillTone.green
                              : CoachingPillTone.info,
                          icon: isCurrent
                              ? Icons.verified_outlined
                              : Icons.history_rounded,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${planItems.length} món',
                    style: TextStyle(
                      color: colors.textWarmMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              selectedPlan['title'] as String? ?? 'Thực đơn 7 ngày',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MealHeroMetric(
                    value: avgKcal == 0 ? '0' : '~$avgKcal',
                    label: 'TB kcal/ngày',
                    valueColor: MetaGymTheme.brandOrange,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MealHeroMetric(
                    value: '$mealSlotCount bữa',
                    label: 'Sáng · Trưa · Tối',
                    valueColor: colors.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MealHeroMetric(
                    value: '$activeDaysCount/7',
                    label: 'Ngày T2 – CN',
                    valueColor: colors.success,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      if (_extractNotes(selectedPlan) case final memberNotes?
          when memberNotes.isNotEmpty)
        _buildPrinciplesCard(colors, notes: memberNotes, editable: false),
      if (planItems.isEmpty)
        MetaGymGlassCard(
          solid: widget.useSolidGlassFallback,
          padding: const EdgeInsets.all(14),
          child: Text(
            selectedPlan['content'] as String? ?? 'Chưa có món ăn chi tiết.',
            style: TextStyle(
              color: colors.textWarmMuted,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
        )
      else
        ..._buildDaySelectorAndMeals(
          colors: colors,
          isLight: isLight,
          items: planItems,
          editable: false,
        ),
    ];
  }

  List<Widget> _buildDaySelectorAndMeals({
    required MetaGymColors colors,
    required bool isLight,
    required List<CoachRecord> items,
    required bool editable,
  }) {
    final dayItems = items
        .where((item) => item['day'] == _selectedDay)
        .toList();
    final dayKcal = dayItems
        .fold<num>(0, (s, item) => s + _itemCalories(item))
        .round();
    final activeDays = {for (final item in items) item['day'] as int?}
        .whereType<int>()
        .toSet();
    final totalKcal = items.fold<num>(0, (s, item) => s + _itemCalories(item));
    final avgKcal = activeDays.isEmpty
        ? 0
        : (totalKcal / activeDays.length).round();
    final canAdd =
        editable && !_busy && _foods.isNotEmpty && _items.length < 210;

    final mealKey = _selectedMeal;
    final entries = <({int originalIndex, CoachRecord record})>[];
    for (var i = 0; i < items.length; i++) {
      final row = items[i];
      if (row['day'] == _selectedDay && row['meal'] == mealKey) {
        entries.add((originalIndex: i, record: row));
      }
    }
    final mealKcal = entries
        .fold<num>(0, (s, e) => s + _itemCalories(e.record))
        .round();

    return [
      MetaGymScheduleCalendar(
        selectorKey: const Key('meal-plan-calendar'),
        selectedDate: _selectedDate,
        mode: _calendarMode,
        onSelectDate: (date) {
          final clean = metaGymDateOnly(date);
          final targetWeek = WeeklyPlanDates.weekStartForDate(clean);
          if (_isWeeklyCoachMode && targetWeek != _weekStart) {
            if (_busy) return;
            if (_isDirty) {
              _notice.show(
                'Hãy lưu thay đổi trước khi đổi tuần.',
                tone: NoticeTone.warning,
              );
              return;
            }
            _onWeekChanged(targetWeek);
            return;
          }
          setState(() {
            _selectedDate = clean;
            _selectedMeal = _firstMealFor(items, _selectedDate.weekday);
          });
        },
        onModeChanged: (mode) => setState(() => _calendarMode = mode),
        badgeCountForDay: (day) => {
          for (final item in items)
            if (item['day'] == day.weekday) item['meal'],
        }.length.clamp(0, 3),
        badgeColorForDay: (_) => colors.success,
        stats: [
          MetaGymCalendarStat(
            label: 'TB kcal/ngày',
            value: avgKcal == 0 ? '0' : '~$avgKcal',
            accent: colors.primaryText,
          ),
          MetaGymCalendarStat(
            label: 'Lịch tuần',
            value: '${activeDays.length}/7',
            accent: colors.success,
          ),
          MetaGymCalendarStat(
            label: 'Ngày chọn',
            value: '$dayKcal kcal',
            accent: colors.reflection,
          ),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: Text(
              '${_dayFull(_selectedDay)} · $dayKcal kcal',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ),
          if (editable)
            Semantics(
              button: true,
              child: MetaGymTap(
                onTap: canAdd ? _add : null,
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    child: Center(
                      child: Text(
                        'Thêm món (${_dayShort(_selectedDay)})',
                        style: TextStyle(
                          color: colors.primaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      _buildMealTabs(colors, isLight, dayItems),
      const SizedBox(height: 10),
      MetaGymGlassCard(
        key: Key('meal-panel-$mealKey'),
        solid: widget.useSolidGlassFallback,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                MetaGymIcon(_mealAsset(mealKey), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _kMealLabels[mealKey] ?? mealKey,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                CoachingPill(
                  label: '$mealKcal kcal',
                  tone: entries.isEmpty
                      ? CoachingPillTone.neutral
                      : CoachingPillTone.green,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (entries.isEmpty)
              Text(
                'Chưa có món ăn cho bữa này.',
                style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
              )
            else
              for (var idx = 0; idx < entries.length; idx++)
                Container(
                  margin: EdgeInsets.only(
                    bottom: idx == entries.length - 1 ? 0 : 8,
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  decoration: BoxDecoration(
                    color: colors.metricPanelBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.metricPanelBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entries[idx].record['foodName'] as String? ?? '',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _details(entries[idx].record),
                              style: TextStyle(
                                color: colors.textWarmMuted,
                                fontSize: 12,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (editable) ...[
                        IconButton(
                          key: Key('meal-edit-grams-$idx'),
                          tooltip: 'Sửa khối lượng',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: _busy
                              ? null
                              : () => _editGrams(entries[idx].originalIndex),
                          icon: MetaGymIcon(
                            MetaGymIcons.commonEdit,
                            size: 18,
                            color: colors.primaryText,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Bỏ món',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: _busy
                              ? null
                              : () => setState(
                                  () => _items.removeAt(
                                    entries[idx].originalIndex,
                                  ),
                                ),
                          icon: MetaGymIcon(
                            MetaGymIcons.commonDelete,
                            size: 18,
                            color: colors.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            if (editable) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: Key('meal-add-to-$mealKey'),
                onPressed: canAdd ? _add : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.primaryText,
                  backgroundColor: colors.metricPanelBg,
                  side: BorderSide(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.45),
                  ),
                  minimumSize: const Size(double.infinity, 46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(
                  'Thêm món vào ${(_kMealLabels[mealKey] ?? mealKey).toLowerCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _buildMealTabs(
    MetaGymColors colors,
    bool isLight,
    List<CoachRecord> dayItems,
  ) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.metricPanelBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.metricPanelBorder),
      ),
      child: Row(
        children: [
          for (final meal in _kMainMealOrder) ...[
            if (meal != _kMainMealOrder.first) const SizedBox(width: 4),
            Expanded(
              child: Builder(
                builder: (context) {
                  final selected = _selectedMeal == meal;
                  final mealItems = dayItems
                      .where((item) => item['meal'] == meal)
                      .toList();
                  final kcal = mealItems
                      .fold<num>(0, (s, item) => s + _itemCalories(item))
                      .round();
                  final radius = BorderRadius.circular(12);
                  return Material(
                    color: selected
                        ? (isLight
                              ? MetaGymTheme.brandOrange.withValues(alpha: 0.14)
                              : colors.chipActiveBg)
                        : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: radius,
                      side: BorderSide(
                        color: selected
                            ? MetaGymTheme.brandOrange.withValues(alpha: 0.7)
                            : Colors.transparent,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: MetaGymTap(
                      key: Key('meal-type-tab-$meal'),
                      borderRadius: radius,
                      onTap: () => setState(() => _selectedMeal = meal),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 7,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  MetaGymIcon(_mealAsset(meal), size: 15),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      _kMealTabLabels[meal] ?? meal,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: selected
                                            ? colors.primaryText
                                            : colors.textSecondary,
                                        fontSize: 13,
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                mealItems.isEmpty ? '—' : '$kcal kcal',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: mealItems.isEmpty
                                      ? colors.textWarmMuted
                                      : colors.success,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MealHeroMetric extends StatelessWidget {
  const _MealHeroMetric({
    required this.value,
    required this.label,
    required this.valueColor,
  });

  final String value;
  final String label;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return MetaGymMetricPanel(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: valueColor,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _MealDayChip extends StatelessWidget {
  const _MealDayChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final radius = BorderRadius.circular(999);

    return Material(
      color: selected
          ? (isLight
                ? MetaGymTheme.brandOrange.withValues(alpha: 0.14)
                : colors.chipActiveBg)
          : colors.metricPanelBg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: selected ? MetaGymTheme.brandOrange : colors.metricPanelBorder,
          width: selected ? 1.2 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: MetaGymTap(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: selected
                            ? (isLight
                                  ? colors.primaryText
                                  : colors.chipActiveText)
                            : colors.textSecondary,
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        height: 1.2,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
