import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';

class CoachAiPlanDraftPage extends StatefulWidget {
  const CoachAiPlanDraftPage({required this.client, super.key});
  final ApiClient client;

  @override
  State<CoachAiPlanDraftPage> createState() => _CoachAiPlanDraftPageState();
}

class _CoachAiPlanDraftPageState extends State<CoachAiPlanDraftPage> {
  final _instruction = TextEditingController();
  List<CoachMemberSummary> _members = [];
  String? _memberId;
  String _mode = 'CREATE';
  bool _loading = true;
  bool _busy = false;
  bool _useWebResearch = false;
  String? _error;
  CoachTrainingApi get _training => CoachTrainingApi(widget.client);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _instruction.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final members = await _training.getMembers();
      if (mounted) {
        setState(
          () => _members = members.where((m) => m.status == 'ACTIVE').toList(),
        );
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được học viên.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _clearError() {
    _error = null;
  }

  Future<void> _edit(TrainingPlan proposal) async {
    final memberId = _memberId!;
    final name = _members
        .firstWhere((m) => m.memberId == _memberId)
        .memberFullName;
    final weekStart = WeeklyPlanDates.resolveCurrentWeekStart();
    final savedDraftId = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CoachPlanFormPage(
          memberId: memberId,
          memberName: name,
          service: _training,
          plan: proposal,
          aiDraft: true,
          weekStart: weekStart,
          weeklyPlanApi: WeeklyPlanApi(widget.client),
          titleOverride: 'Xem & chỉnh bản nháp tuần',
        ),
      ),
    );
    if (!mounted || savedDraftId == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã lưu bản nháp giáo án tuần.')),
    );
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute(
        builder: (_) => CoachPlanDetailPage(
          memberId: memberId,
          memberName: name,
          service: _training,
          initialWeekStart: weekStart,
        ),
      ),
    );
  }

  Future<void> _generate() async {
    if (_busy) return;
    if (_memberId == null || _instruction.text.trim().length < 3) {
      setState(
        () => _error = 'Chọn học viên và nhập yêu cầu tạo hoặc chỉnh giáo án.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.client.post<Map<String, dynamic>>(
        '/coach/members/${Uri.encodeComponent(_memberId!)}/ai-plan-drafts',
        body: {
          'mode': _mode,
          'instruction': _instruction.text.trim(),
          'useWebResearch': _useWebResearch,
        },
        receiveTimeout: const Duration(seconds: 120),
        decode: (data) => Map<String, dynamic>.from(data as Map),
      );
      if (!mounted) return;
      // This proposal exists only in this review session. Confirmation is the
      // first write, through saveCurrent's atomic training-plan update.
      final data = Map<String, dynamic>.from(result.data['draft'] as Map);
      final proposal = TrainingPlan.fromJson({
        ...data,
        'id': '',
        'status': 'PREVIEW',
        'version': 0,
        'aiReviewNotes': data['aiReviewNotes'] ?? result.data['summary'],
        'days': (data['days'] as List).map((rawDay) {
          final day = Map<String, dynamic>.from(rawDay as Map);
          return {
            ...day,
            'exercises': (day['exercises'] as List)
                .asMap()
                .entries
                .map(
                  (entry) => {
                    ...Map<String, dynamic>.from(entry.value as Map),
                    'exerciseName': (entry.value as Map)['exerciseName'] ?? '',
                    'displayOrder': entry.key + 1,
                  },
                )
                .toList(),
          };
        }).toList(),
      });
      await _edit(proposal);
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.code == 'AI_TEMPORARILY_UNAVAILABLE'
              ? 'AI đang quá tải hoặc phản hồi chậm sau các lần thử tự động. Hãy thử lại; giáo án hiện tại vẫn được giữ nguyên.'
              : error.message,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Không tạo hoặc mở được giáo án AI. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(title: const Text('Giáo án AI cho học viên')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'AI đề xuất giáo án để bạn kiểm tra và chỉnh sửa. Chỉ lưu khi bạn xác nhận áp dụng. Thoát màn xem/sửa sẽ bỏ kết quả chưa áp dụng.',
                ),
                const SizedBox(height: 20),
                if (_members.isEmpty) ...[
                  const Text('Chưa có học viên đang hoạt động để tạo giáo án.'),
                  TextButton(onPressed: _load, child: const Text('Tải lại')),
                ] else ...[
                  DropdownButtonFormField<String>(
                    key: const Key('coach-ai-member'),
                    initialValue: _memberId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Học viên'),
                    items: _members
                        .map(
                          (m) => DropdownMenuItem(
                            value: m.memberId,
                            child: Text(
                              m.memberFullName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _memberId = value;
                            _clearError();
                          }),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: const Key('coach-ai-mode'),
                    initialValue: _mode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Bạn muốn AI hỗ trợ',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'CREATE',
                        child: Text('Tạo giáo án mới'),
                      ),
                      DropdownMenuItem(
                        value: 'REVISE',
                        child: Text('Chỉnh giáo án đang áp dụng'),
                      ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _mode = value!;
                            _clearError();
                          }),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('coach-ai-instruction'),
                    controller: _instruction,
                    enabled: !_busy,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      labelText: 'Yêu cầu cho AI',
                      hintText: 'Ví dụ: Lên lịch tăng cơ 3 buổi/tuần, mỗi buổi 45 phút.',
                    ),
                    onChanged: (_) => setState(_clearError),
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('coach-ai-web-research'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tra cứu nguồn nghiên cứu'),
                    subtitle: const Text(
                      'Ưu tiên hồ sơ và giáo án trong app; nguồn ngoài chỉ bổ sung căn cứ.',
                    ),
                    value: _useWebResearch,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _useWebResearch = value;
                            _clearError();
                          }),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const Key('coach-ai-generate'),
                    onPressed: _busy ? null : _generate,
                    child: Text(_busy ? 'Đang tạo giáo án…' : 'Tạo giáo án AI'),
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(_error!, style: TextStyle(color: colors.error)),
                  ),
              ],
            ),
    );
  }
}
