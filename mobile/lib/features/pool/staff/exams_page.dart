import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api.dart';
import '../../../core/json.dart';
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_frame.dart';
import '../pool_messages.dart';
import '../pool_util.dart';
import '../pool_widgets.dart';

/// Staff: exams drawn from the approved questions, and the builder for a new one.
class ExamsPage extends StatelessWidget {
  const ExamsPage({super.key, required this.courseId});
  final int courseId;
  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: courseId,
        title: PmExams.title,
        section: PoolSection.exams,
        staffOnly: true,
        builder: (context, me) => _Exams(me: me),
      );
}

class _Exams extends StatefulWidget {
  const _Exams({required this.me});
  final PoolMe me;
  @override
  State<_Exams> createState() => _ExamsState();
}

class _ExamsState extends State<_Exams> {
  List<Json> _exams = const [];
  List<Json> _chapters = const [];
  bool _loaded = false;
  String _error = '';
  bool _busy = false;
  late final _title = TextEditingController(text: PmExams.defaultTitle(widget.me.code));
  final _counts = <int, TextEditingController>{};
  int _forms = 2;
  bool _skipFlagged = true;

  int get _courseId => widget.me.courseId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    for (final c in _counts.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<List<Json>>([poolApi.exams(_courseId), poolApi.chapters(_courseId)]);
      if (!mounted) return;
      setState(() {
        _exams = r[0];
        _chapters = r[1];
        for (final c in _chapters) {
          _counts.putIfAbsent(c.integer('id'), () => TextEditingController()..addListener(_changed));
        }
        _loaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _loaded = true;
        });
      }
    }
  }

  void _changed() => setState(() {});

  Map<String, int> get _countMap => {for (final c in _chapters) '${c.integer('id')}': int.tryParse(_counts[c.integer('id')]?.text.trim() ?? '') ?? 0};

  int get _total => examTotal(_countMap);

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final id = await poolApi.createExam(_courseId, {'title': _title.text, 'forms': _forms, 'skip_flagged': _skipFlagged, 'counts': _countMap});
      if (!mounted) return;
      setState(() => _busy = false);
      await context.push('${widget.me.base}/staff/exams/$id');
      if (mounted) await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.sis.muted;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(PmExams.intro, style: context.text.bodySmall),
      const SizedBox(height: 12),
      if (!_loaded) const LoadingView(),
      for (final e in _exams)
        TapCard(
          onTap: () async {
            await context.push('${widget.me.base}/staff/exams/${e.integer('id')}');
            if (mounted) await _load();
          },
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.str('title'), style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(PmExams.meta(e.integer('questions'), e.integer('forms'), fmtDateTime(e.date('created_at'))), style: context.text.bodySmall),
              ]),
            ),
            Icon(Icons.chevron_right, color: muted, size: 20),
          ]),
        ),
      const Eyebrow(PmExams.newTitle),
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _title, maxLength: 120, decoration: const InputDecoration(labelText: PmExams.titleLabel, counterText: '')),
          const SizedBox(height: 14),
          Text(PmExams.fromEach, style: context.text.titleSmall),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text(PmExams.chapter, style: context.text.labelSmall)),
            SizedBox(width: 84, child: Text(PmExams.approved, style: context.text.labelSmall, textAlign: TextAlign.right)),
            const SizedBox(width: 12),
            SizedBox(width: 76, child: Text(PmExams.take, style: context.text.labelSmall, textAlign: TextAlign.center)),
          ]),
          const Divider(height: 12),
          for (final c in _chapters)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(c.str('title'), style: context.text.bodyMedium)),
                SizedBox(width: 84, child: Text('${c.integer('approved')}', style: mono(context, size: 14, color: muted), textAlign: TextAlign.right)),
                const SizedBox(width: 12),
                SizedBox(
                  width: 76,
                  child: TextField(
                    controller: _counts[c.integer('id')],
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                    style: mono(context, size: 15),
                    decoration: InputDecoration(
                      hintText: '0',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                      // More than the pool has: the server will refuse the draw.
                      errorText: (int.tryParse(_counts[c.integer('id')]?.text ?? '') ?? 0) > c.integer('approved') ? '' : null,
                      errorStyle: const TextStyle(height: 0, fontSize: 0),
                    ),
                  ),
                ),
              ]),
            ),
          const Divider(height: 12),
          Row(children: [
            Expanded(child: Text(PmExams.total, style: context.text.titleSmall)),
            SizedBox(width: 76, child: Text('$_total', style: mono(context, size: 16, weight: FontWeight.w600), textAlign: TextAlign.center)),
          ]),
          const SizedBox(height: 16),
          Text(PmExams.forms, style: context.text.titleSmall),
          const SizedBox(height: 6),
          ChoiceTabs<int>(
            items: const [(1, '1 (A)'), (2, '2 (A, B)'), (3, '3 (A, B, C)'), (4, '4 (A, B, C, D)')],
            selected: _forms,
            onSelected: (n) => setState(() => _forms = n),
          ),
          const SizedBox(height: 6),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _skipFlagged,
            onChanged: (v) => setState(() => _skipFlagged = v ?? true),
            title: Text(PmExams.skipFlagged, style: context.text.bodyMedium),
          ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: Notice(_error, tone: Tone.danger)),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _busy || _total == 0 ? null : _create,
              icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.shuffle, size: 18),
              label: const Text(PmExams.draw),
            ),
          ),
        ]),
      ),
    ]);
  }
}
