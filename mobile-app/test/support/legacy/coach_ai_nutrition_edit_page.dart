import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';

class CoachAiNutritionEditPage extends StatefulWidget {
  const CoachAiNutritionEditPage({
    required this.client,
    required this.payload,
    required this.onSave,
    super.key,
  });

  final ApiClient client;
  final Map<String, dynamic> payload;
  final Future<void> Function(Map<String, Object?> payload) onSave;

  @override
  State<CoachAiNutritionEditPage> createState() =>
      _CoachAiNutritionEditPageState();
}

class _CoachAiNutritionEditPageState extends State<CoachAiNutritionEditPage> {
  late final TextEditingController _title = TextEditingController(
    text: widget.payload['title'] as String,
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.payload['notes'] as String?,
  );
  late final List<Map<String, dynamic>> _items =
      (widget.payload['items'] as List)
          .map((i) => Map<String, dynamic>.from(i as Map))
          .toList();
  List<Map<String, dynamic>> _foods = [];
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final response = await widget.client.get<List<Map<String, dynamic>>>(
        '/nutrition-foods',
        decode: (v) => (v as List)
            .map((f) => Map<String, dynamic>.from(f as Map))
            .toList(),
      );
      if (mounted) setState(() => _foods = response.data);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không tải được danh mục thực phẩm.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_title.text.trim().isEmpty ||
        _items.isEmpty ||
        _items.any(
          (i) =>
              i['foodId'] == null ||
              !_foods.any((f) => f['id'] == i['foodId']) ||
              (i['grams'] as num? ?? 0) <= 0 ||
              (i['grams'] as num) > 10000,
        )) {
      setState(
        () => _error =
            'Nhập tên thực đơn, chọn thực phẩm và khẩu phần hợp lệ (1–10000 g).',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave({
        'title': _title.text.trim(),
        'notes': _notes.text.trim(),
        'items': _items
            .map(
              (i) => {
                'day': i['day'],
                'meal': i['meal'],
                'foodId': i['foodId'],
                'grams': i['grams'],
              },
            )
            .toList(),
      });
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không lưu được thay đổi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int? _liveKcal(Map<String, dynamic> item) {
    final grams = item['grams'] as num?;
    if (grams == null || grams <= 0) return null;
    final food = _foods.where((f) => f['id'] == item['foodId']).firstOrNull;
    final per100 = food?['kcalPer100g'] as num? ?? item['kcalPer100g'] as num?;
    if (per100 == null) return null;
    return (grams * per100 / 100).round();
  }

  InputDecoration _fieldDecoration(
    MetaGymColors colors, {
    required String labelText,
    String? suffixText,
  }) {
    return InputDecoration(
      labelText: labelText,
      suffixText: suffixText,
      labelStyle: TextStyle(color: colors.textSecondary, fontSize: 14),
      suffixStyle: TextStyle(
        color: colors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      counterStyle: TextStyle(
        color: colors.textSecondary,
        fontSize: 11,
        fontFeatures: MetaGymTheme.tabularFigures,
      ),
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
        borderSide: BorderSide(color: colors.focus, width: 2),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors, {
    required double gutter,
  }) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
      child: Row(
        children: [
          if (canPop) ...[
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonBack,
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Quay lại',
              onTap: _busy ? null : () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Text(
              'Chỉnh thực đơn • Chưa gửi',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard(MetaGymColors colors) {
    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MetaGymIcon(
                MetaGymIcons.nutritionCoachPlan,
                size: 18,
                color: colors.success,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Thông tin thực đơn',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const CoachingPill(
                label: 'Chưa gửi',
                tone: CoachingPillTone.amber,
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _title,
            enabled: !_busy,
            maxLength: 150,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            decoration: _fieldDecoration(colors, labelText: 'Tên thực đơn'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notes,
            enabled: !_busy,
            maxLines: 3,
            maxLength: 4000,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              height: 1.45,
            ),
            decoration: _fieldDecoration(
              colors,
              labelText: 'Lưu ý dinh dưỡng',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemCard(
    MetaGymColors colors, {
    required bool isLight,
    required int index,
    required Map<String, dynamic> item,
  }) {
    final kcal = _liveKcal(item);
    final dropdownBg = isLight ? colors.surface : colors.overlayGlass;

    final dayField = DropdownButtonFormField<int>(
      initialValue: item['day'] as int,
      isExpanded: true,
      dropdownColor: dropdownBg,
      style: TextStyle(color: colors.textPrimary, fontSize: 14),
      decoration: _fieldDecoration(colors, labelText: 'Ngày'),
      items: [
        for (var d = 1; d <= 7; d++)
          DropdownMenuItem(
            value: d,
            child: Text(
              d == 7 ? 'Chủ nhật' : 'Thứ ${d + 1}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _busy ? null : (v) => setState(() => item['day'] = v),
    );

    final mealField = DropdownButtonFormField<String>(
      initialValue: item['meal'] as String,
      isExpanded: true,
      dropdownColor: dropdownBg,
      style: TextStyle(color: colors.textPrimary, fontSize: 14),
      decoration: _fieldDecoration(colors, labelText: 'Bữa'),
      items: const [
        DropdownMenuItem(
          value: 'BREAKFAST',
          child: Text('Sáng', overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'LUNCH',
          child: Text('Trưa', overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'DINNER',
          child: Text('Tối', overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'SNACK',
          child: Text('Phụ', overflow: TextOverflow.ellipsis),
        ),
      ],
      onChanged: _busy ? null : (v) => setState(() => item['meal'] = v),
    );

    return MetaGymGlassCard(
      key: ObjectKey(item),
      solid: false,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CoachingPill(
                label: 'Món #${index + 1}',
                tone: CoachingPillTone.neutral,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: kcal != null
                    ? Text(
                        '~$kcal kcal',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.success,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: colors.error,
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: _busy
                    ? null
                    : () => setState(() => _items.remove(item)),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text(
                  'Xóa món',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 260) {
                return Column(
                  children: [dayField, const SizedBox(height: 10), mealField],
                );
              }
              return Row(
                children: [
                  Expanded(child: dayField),
                  const SizedBox(width: 10),
                  Expanded(child: mealField),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _foods.any((f) => f['id'] == item['foodId'])
                ? item['foodId'] as String?
                : null,
            isExpanded: true,
            dropdownColor: dropdownBg,
            style: TextStyle(color: colors.textPrimary, fontSize: 14),
            decoration: _fieldDecoration(colors, labelText: 'Thực phẩm'),
            items: _foods.map((f) {
              final name = f['name'] as String;
              final per100 = f['kcalPer100g'];
              final text = per100 is num
                  ? '$name · ${per100.round()} kcal/100g'
                  : name;
              return DropdownMenuItem(
                value: f['id'] as String,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            onChanged: _busy
                ? null
                : (v) => setState(() => item['foodId'] = v),
          ),
          const SizedBox(height: 10),
          TextFormField(
            initialValue: item['grams'].toString(),
            enabled: !_busy,
            keyboardType: TextInputType.number,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: MetaGymTheme.tabularFigures,
            ),
            decoration: _fieldDecoration(
              colors,
              labelText: 'Khẩu phần (g)',
              suffixText: 'g',
            ),
            onChanged: (v) => setState(() {
              item['grams'] = int.tryParse(v) ?? 0;
            }),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const MetaGymBackground(),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _buildHeader(context, colors, gutter: gutter),
                  Expanded(
                    child: _loading
                        ? ListView(
                            padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 32),
                            children: const [MetaGymCalendarPageSkeleton()],
                          )
                        : SingleChildScrollView(
                            padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildInfoCard(colors),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Danh sách món theo ngày',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: colors.textPrimary,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      CoachingPill(
                                        label: '${_items.length} món',
                                        tone: CoachingPillTone.green,
                                      ),
                                    ],
                                  ),
                                ),
                                for (var i = 0; i < _items.length; i++)
                                  _buildItemCard(
                                    colors,
                                    isLight: isLight,
                                    index: i,
                                    item: _items[i],
                                  ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: colors.primaryText,
                                    backgroundColor: colors.metricPanelBg,
                                    minimumSize: const Size(double.infinity, 48),
                                    side: BorderSide(
                                      color: MetaGymTheme.primary.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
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
                                  onPressed: _busy
                                      ? null
                                      : () => setState(
                                          () => _items.add({
                                            'day': 1,
                                            'meal': 'BREAKFAST',
                                            'grams': 100,
                                          }),
                                        ),
                                  icon: const Icon(Icons.add_rounded, size: 20),
                                  label: const Text('Thêm món'),
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 12),
                                  CoachingErrorBanner(message: _error!),
                                ],
                                if (_foods.isEmpty) ...[
                                  const SizedBox(height: 10),
                                  CoachingSecondaryButton(
                                    label: 'Tải lại danh mục',
                                    onPressed: _load,
                                    expand: true,
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                  _buildSaveBar(colors, gutter: gutter),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSaveBar(MetaGymColors colors, {required double gutter}) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.canvas.withValues(alpha: 0.0),
            colors.canvas.withValues(alpha: 0.90),
            colors.canvas,
          ],
          stops: const [0.0, 0.30, 1.0],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 14),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('coach-ai-nutrition-save'),
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrangeAccessible,
                foregroundColor: MetaGymTheme.onPrimary,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: _busy || _loading ? null : _save,
              child: Text(_busy ? 'Đang lưu…' : 'Lưu thay đổi'),
            ),
          ),
        ),
      ),
    );
  }
}
