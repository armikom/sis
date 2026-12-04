import 'package:fl_chart/fl_chart.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/json.dart';
import '../../ui/html.dart';
import '../../ui/topics.dart';
import '../../ui/widgets.dart';
import 'course_notes.dart';
import 'detail_logic.dart';
import 'exam_api.dart';
import 'exam_export_sheet.dart';
import 'exam_widgets.dart';
import 'memory_logic.dart';
import 'models.dart';
import 'transfer_tab.dart';

/// Exam of a course for its staff: results per student, analysis per question / topic / student, the questions,
/// publishing, the "results are out" mail, the grade export (docs/11-EXAMS.md §4.1, §4.4) and the transfer analysis
/// against question pairs on earlier exams.
class ExamDetailPage extends StatefulWidget {
  const ExamDetailPage({super.key, required this.examId});
  final int examId;
  @override
  State<ExamDetailPage> createState() => _ExamDetailPageState();
}

enum _Tab { results, analysis, questions, transfer }

class _ExamDetailPageState extends State<ExamDetailPage> {
  Exam? _exam;
  List<RosterEntry> _roster = const [];
  List<ExamResult> _results = const [];
  Json? _analysis;
  String? _error;
  String? _analysisError;
  TransferData? _transfer;
  String? _transferError;
  _Tab _tab = _Tab.results;
  bool _publishing = false;
  String _query = '';
  ResultStatus? _filter;

  int get id => widget.examId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final exam = await fetchExam(id);
      if (!mounted) return;
      setState(() {
        _exam = exam;
        _error = null;
      });
      final both = await Future.wait([fetchRoster(exam.courseId), fetchResults(id)]);
      if (!mounted) return;
      setState(() {
        _roster = both[0] as List<RosterEntry>;
        _results = both[1] as List<ExamResult>;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    await _loadAnalysis();
    if (_transfer != null || _tab == _Tab.transfer) await _loadTransfer();
  }

  Future<void> _loadTransfer() async {
    try {
      final t = await fetchTransfer(id);
      if (mounted) {
        setState(() {
          _transfer = t;
          _transferError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _transferError = errorText(e));
    }
  }

  void _selectTab(_Tab tab) {
    setState(() => _tab = tab);
    if (tab == _Tab.transfer && _transfer == null) _loadTransfer();
  }

  /// The note form of the course memory, pre-filled with the transfer summary and tied to this exam.
  Future<void> _addTransferNote(Exam e, TransferData t) async {
    final saved = await showNoteForm(
      context,
      courseId: e.courseId,
      initial: NoteRequest(body: transferNoteText(t), examId: e.id),
      options: NoteOptions(
        topics: distinctLabels(e.questions.map((q) => q.topic)),
        students: [for (final r in _roster) (r.studentNo, r.fullName)],
        exams: [(e.id, e.title), for (final c in t.candidates) (c.examId, c.title)],
      ),
    );
    if (saved != null && mounted) showToast(context, 'Not ders hafızasına eklendi.');
  }

  Future<void> _loadAnalysis() async {
    try {
      final a = await fetchAnalysis(id);
      if (mounted) {
        setState(() {
          _analysis = a;
          _analysisError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _analysisError = errorText(e));
    }
  }

  Future<void> _reloadExam() async {
    final e = await fetchExam(id);
    if (mounted) setState(() => _exam = e);
  }

  /// Publish: students see their results and the answer key. The exam is read again for the server's state.
  Future<void> _togglePublish(Exam e) async {
    final publish = !e.published;
    final ok = await confirmDialog(
      context,
      title: publish ? 'Sınav yayınlansın mı?' : 'Yayından kaldırılsın mı?',
      message: publish
          ? '"${e.title}" yayınlansın mı? Öğrenciler kendi sonuçlarını, cevaplarını ve cevap anahtarını görebilecek.'
          : '"${e.title}" yayından kaldırılsın mı? Öğrenciler bu sınavın sonuçlarını artık göremeyecek.',
      confirmLabel: publish ? 'Yayınla' : 'Yayından kaldır',
    );
    if (!ok || !mounted) return;
    setState(() {
      _publishing = true;
      _error = null;
    });
    try {
      await publishExam(e.id, publish);
      await _reloadExam();
    } catch (err) {
      if (mounted) setState(() => _error = errorText(err));
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _deleteResult(ResultRow r) async {
    final ok = await confirmDialog(context,
        title: 'Sonuç silinsin mi?', message: '${r.studentNo} — ${r.fullName} öğrencisinin sonucu silinsin mi?', confirmLabel: 'Sil', danger: true);
    if (!ok || !mounted) return;
    setState(() => _error = null);
    try {
      await deleteResult(id, r.studentNo);
      final results = await fetchResults(id);
      if (!mounted) return;
      setState(() => _results = results);
      await _loadAnalysis();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _openNotify(Exam e) async {
    // Results whose student has an e-mail on the roster (the mail goes only to them).
    final emails = {for (final r in _roster) r.studentNo: (r.email ?? '').trim().isNotEmpty};
    final withEmail = _results.where((r) => emails[r.studentNo] ?? false).length;
    await showAdaptiveSheet<void>(
      context,
      title: 'Öğrencilere e-posta',
      builder: (_) => _NotifyForm(exam: e, results: _results.length, withEmail: withEmail, onSent: _reloadExam),
    );
  }

  /// Opens a sub screen (entry, editor, printouts) and reads everything again on return.
  Future<void> _go(String location) async {
    await context.push(location);
    if (mounted) await _load();
  }

  void _openExport(Exam e) => showExamExportSheet(context, exam: e, roster: _roster, results: _results);

  @override
  Widget build(BuildContext context) {
    final e = _exam;
    return PageScaffold(
      title: e?.title ?? 'Sınav',
      subtitle: e == null ? null : '${e.courseCode} · ${e.courseName}',
      backTo: e == null ? '/t' : '/t/courses/${e.courseId}',
      maxWidth: 1180,
      onRefresh: _load,
      child: e == null
          ? (_error != null
              ? ErrorView(
                  message: _error!,
                  onRetry: () {
                    setState(() => _error = null);
                    _load();
                  })
              : const LoadingView())
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_error!, tone: Tone.danger)),
              _header(e),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                // Four segments: on a phone without icons so that they fit the width.
                child: SegmentedButton<_Tab>(
                  showSelectedIcon: false,
                  segments: [
                    for (final (tab, label, icon) in const [
                      (_Tab.results, 'Sonuçlar', Icons.fact_check_outlined),
                      (_Tab.analysis, 'Analiz', Icons.insights_outlined),
                      (_Tab.questions, 'Sorular', Icons.quiz_outlined),
                      (_Tab.transfer, 'Transfer', Icons.compare_arrows),
                    ])
                      ButtonSegment(
                        value: tab,
                        label: Text(label),
                        icon: context.isCompact ? null : Icon(icon, size: 18),
                        tooltip: tab == _Tab.transfer ? 'Transfer analizi: önceki sınavlardaki eş sorularla karşılaştırma' : null,
                      ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => _selectTab(s.first),
                ),
              ),
              const SizedBox(height: 16),
              switch (_tab) {
                _Tab.results => _resultsTab(e),
                _Tab.analysis => _analysisTab(e),
                _Tab.questions => _questionsTab(e),
                _Tab.transfer => _transferTab(e),
              },
            ]),
    );
  }

  /* ---------- header ---------- */

  Widget _header(Exam e) {
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${formatExamDate(e.examDate)} · ${e.questions.length} soru · toplam ${formatNumber(e.totalPoints)} puan', style: context.text.bodyMedium),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Pill(e.published ? 'Öğrencilere açık' : 'Yayınlanmadı', tone: e.published ? Tone.success : Tone.warning, icon: e.published ? Icons.visibility_outlined : Icons.visibility_off_outlined),
          if (e.published)
            OutlinedButton(onPressed: _publishing ? null : () => _togglePublish(e), child: const Text('Yayından kaldır'))
          else
            FilledButton(onPressed: _publishing ? null : () => _togglePublish(e), child: const Text('Öğrencilere yayınla')),
          if (e.published)
            Tooltip(
              message: 'Sonuçların açıklandığını öğrencilere e-postayla bildir',
              child: OutlinedButton.icon(onPressed: () => _openNotify(e), icon: const Icon(Icons.mail_outline, size: 18), label: const Text('Öğrencilere e-posta gönder')),
            ),
          if (e.published && e.notifiedAt != null) Text('Son gönderim: ${fmtDateTime(e.notifiedAt)} · ${e.notifiedCount ?? 0} öğrenci', style: context.text.bodySmall),
        ]),
        const Divider(height: 28),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: () => _go('/t/exams/$id/entry'), icon: const Icon(Icons.keyboard_alt_outlined, size: 18), label: const Text('Cevap gir')),
          OutlinedButton.icon(onPressed: () => _go('/t/exams/$id/edit'), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Düzenle')),
          Tooltip(
            message: 'Her öğrenci için soru, verilen cevap, doğru cevap ve puanları içeren yazdırılabilir döküm',
            child: OutlinedButton.icon(onPressed: () => context.push('/t/exams/$id/sheets'), icon: const Icon(Icons.print_outlined, size: 18), label: const Text('Öğrenci dökümleri')),
          ),
          OutlinedButton.icon(onPressed: () => _openExport(e), icon: const Icon(Icons.download_outlined, size: 18), label: const Text('Not dışa aktar')),
          OutlinedButton.icon(
              onPressed: () => context.push('/t/courses/${e.courseId}/learning'), icon: const Icon(Icons.school_outlined, size: 18), label: const Text('Öğrenme durumu')),
        ]),
      ]),
    );
  }

  /* ---------- results ---------- */

  Widget _resultsTab(Exam e) {
    final rows = mergeRows(_roster, _results, e.totalPoints);
    final counts = statusCounts(rows);
    final visible = filterRows(rows, _filter, _query);
    final entered = rows.where((r) => r.status != ResultStatus.missing).length;
    const filters = <(ResultStatus?, String)>[(null, 'Tümü'), (ResultStatus.missing, 'Girilmedi'), (ResultStatus.partial, 'Eksik'), (ResultStatus.complete, 'Tamam')];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text.rich(TextSpan(children: [
        TextSpan(text: '$entered', style: const TextStyle(fontWeight: FontWeight.w700)),
        TextSpan(text: ' / ${rows.length} öğrenci için sonuç girildi.'),
      ])),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: TextField(
            decoration: const InputDecoration(hintText: 'Numara veya ad ara', prefixIcon: Icon(Icons.search, size: 20), isDense: true),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        for (final (key, label) in filters)
          ChoiceChip(label: Text('$label (${counts[key]})'), selected: _filter == key, onSelected: (_) => setState(() => _filter = key)),
      ]),
      const SizedBox(height: 12),
      if (rows.isEmpty)
        const EmptyView(message: 'Henüz öğrenci listesi veya sonuç yok.')
      else if (visible.isEmpty)
        const EmptyView(message: 'Eşleşen öğrenci yok.', icon: Icons.search_off)
      else
        ListCard(children: [
          if (!context.isCompact)
            _TableRow(header: true, cells: const [
              _C(Text('No'), width: 110),
              _C(Text('Ad Soyad'), flex: 3),
              _C(Text('Toplam'), width: 80, right: true),
              _C(Text('Yüzde'), width: 70, right: true),
              _C(Text('Durum'), width: 120),
              _C(SizedBox.shrink(), flex: 4),
            ]),
          for (final r in visible) _resultRow(r),
        ]),
    ]);
  }

  Widget _statusPill(ResultStatus s) => Pill(statusLabels[s]!, tone: switch (s) { ResultStatus.missing => Tone.info, ResultStatus.partial => Tone.warning, ResultStatus.complete => Tone.success });

  Widget _resultRow(ResultRow r) {
    final missing = r.status == ResultStatus.missing;
    final entry = Uri(path: '/t/exams/$id/entry', queryParameters: {'student': r.studentNo}).toString();
    final sheet = Uri(path: '/t/exams/$id/sheets', queryParameters: {'student': r.studentNo}).toString();
    final actions = Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 4, children: [
      OutlinedButton(onPressed: () => _go(entry), child: Text(missing ? 'Gir' : 'Düzenle')),
      if (!missing) ...[
        Tooltip(message: 'Öğrencinin sınav dökümü', child: OutlinedButton(onPressed: () => context.push(sheet), child: const Text('Döküm'))),
        IconButton(tooltip: 'Sonucu sil', icon: Icon(Icons.close, size: 18, color: context.sis.danger), onPressed: () => _deleteResult(r)),
      ],
    ]);
    if (context.isCompact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.fullName.isEmpty ? '—' : r.fullName, style: context.text.titleSmall),
                Text(r.studentNo, style: mono(context, size: 13, color: context.sis.muted)),
              ]),
            ),
            if (!missing) ...[
              Text('${formatNumber(r.totalPoints)} · ${formatPercent(r.percent)}', style: mono(context, size: 14, weight: FontWeight.w600)),
              const SizedBox(width: 8),
            ],
          ]),
          const SizedBox(height: 6),
          Row(children: [
            _statusPill(r.status),
            const SizedBox(width: 8),
            Expanded(child: actions),
          ]),
        ]),
      );
    }
    return _TableRow(cells: [
      _C(Text(r.studentNo, style: mono(context, size: 13)), width: 110),
      _C(Text(r.fullName, overflow: TextOverflow.ellipsis), flex: 3),
      _C(Text(r.totalPoints == null ? '—' : formatNumber(r.totalPoints), style: mono(context, size: 13)), width: 80, right: true),
      _C(Text(formatPercent(r.percent), style: mono(context, size: 13)), width: 70, right: true),
      _C(FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _statusPill(r.status)), width: 120),
      _C(actions, flex: 4, right: true),
    ]);
  }

  /* ---------- questions ---------- */

  Widget _questionsTab(Exam e) {
    if (e.questions.isEmpty) return const EmptyView(message: 'Bu sınavda soru yok.');
    final groups = {for (final g in e.groups) g.id: g};
    final qs = e.sortedQuestions;
    final anyTopics = qs.any((q) => q.topics.isNotEmpty);
    final children = <Widget>[
      if (!anyTopics)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Notice('Sorulara henüz konu bağlanmadı. Konular sınav düzenleme ekranında seçilebilir; havuzdan gelen sorular havuz sorusunun konularını da taşır.', tone: Tone.warning),
        ),
    ];
    int? prev;
    for (final q in qs) {
      final gid = q.groupId;
      final head = gid != null && gid != prev ? groups[gid] : null;
      prev = gid;
      if (head != null) children.add(_groupCard(head));
      children.add(Padding(padding: EdgeInsets.only(left: gid != null ? 18 : 0, bottom: 8), child: _QuestionCard(q)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _groupCard(ExamGroup g) => AccentBox(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        barWidth: 4,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '${g.label}. ', style: mono(context, weight: FontWeight.w700)),
            TextSpan(text: 'Soru grubu · ${g.questionIds.length} alt soru', style: context.text.bodySmall),
          ])),
          const SizedBox(height: 4),
          QuestionContent(html: g.html, text: g.text),
        ]),
      );

  /* ---------- transfer ---------- */

  Widget _transferTab(Exam e) {
    final t = _transfer;
    if (t == null) {
      return _transferError != null
          ? ErrorView(
              message: _transferError!,
              onRetry: () {
                setState(() => _transferError = null);
                _loadTransfer();
              })
          : const LoadingView();
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Transfer analizi', style: context.text.titleMedium),
      const SizedBox(height: 4),
      TransferTab(
        exam: e,
        data: t,
        onData: (next) => setState(() => _transfer = next),
        onAddNote: (data) => _addTransferNote(e, data),
      ),
    ]);
  }

  /* ---------- analysis ---------- */

  Widget _analysisTab(Exam e) {
    final a = _analysis;
    if (a == null) {
      return _analysisError != null
          ? ErrorView(
              message: _analysisError!,
              onRetry: () {
                setState(() => _analysisError = null);
                _loadAnalysis();
              })
          : const LoadingView();
    }
    if (a.integer('resultCount') == 0) {
      return SectionCard(
        child: EmptyView(
          message: 'Henüz analiz edilecek sonuç yok.\nÖğrenci cevaplarını girdikten sonra soru, konu ve öğrenci bazında analiz burada görünür.',
          icon: Icons.insights_outlined,
          action: FilledButton(onPressed: () => _go('/t/exams/$id/entry'), child: const Text('Cevap gir')),
        ),
      );
    }
    final total = a.number('totalPoints');
    String share(double? v) => formatPercent(v == null || total <= 0 ? null : v / total);
    final questions = a.list('questions');
    final topics = sortByRateAsc(a.list('topics'), (t) => t.numOrNull('successRate'));
    final students = sortByRateAsc(a.list('students'), (s) => s.numOrNull('percent'));
    final correct = {for (final q in e.questions) q.id: q.correctChoice};
    final labels = {for (final q in e.questions) q.id: q.letters};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_analysisError != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_analysisError!, tone: Tone.danger)),
      AutoGrid(minItemWidth: 140, children: [
        for (final (label, key) in const [('Ortalama', 'average'), ('Ortanca', 'median'), ('En düşük', 'min'), ('En yüksek', 'max')])
          _StatCard(label: label, value: formatNumber(a.numOrNull(key)), note: share(a.numOrNull(key))),
        _StatCard(label: 'Sonuç sayısı', value: '${a.integer('resultCount')}', note: 'toplam ${formatNumber(total)} puan'),
      ]),
      const SizedBox(height: 16),
      AutoGrid(minItemWidth: 340, gap: 16, children: [
        SectionCard(
          title: 'Puan dağılımı',
          subtitle: 'Öğrenci sayısı, toplam puanın yüzdesine göre',
          child: _ScoreDistribution(percents: [for (final s in students) s.numOrNull('percent')]),
        ),
        SectionCard(
          title: 'Soru başarıları',
          subtitle: 'Her sorunun başarı yüzdesi',
          child: _QuestionSuccessChart(questions: questions),
        ),
      ]),
      const Eyebrow('Sorular'),
      ListCard(children: [
        for (final q in questions)
          _analysisQuestion(q, correct[q.integer('questionId')], labels[q.integer('questionId')] ?? const []),
      ]),
      const Eyebrow('Konular'),
      if (topics.isEmpty)
        const Notice('Konu analizi için sorulara konu (kazanım) ekleyin: sınavı düzenleyip her sorunun “Konu” alanını doldurun.', tone: Tone.warning)
      else
        ListCard(children: [
          for (final t in topics)
            Container(
              color: rateLevel(t.numOrNull('successRate')) == RateLevel.danger ? context.sis.dangerSoft : null,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(t.str('topic'), style: context.text.titleSmall)),
                  if (rateLevel(t.numOrNull('successRate')) == RateLevel.danger) const Pill('Zayıf', tone: Tone.danger),
                ]),
                const SizedBox(height: 6),
                RateBar(t.numOrNull('successRate')),
                const SizedBox(height: 4),
                Text('${t.integer('questionCount')} soru · ${t.integer('weakStudentCount')} zayıf öğrenci', style: context.text.bodySmall),
              ]),
            ),
        ]),
      const Eyebrow('Öğrenciler'),
      ListCard(children: [
        for (final s in students)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: s.str('studentNo'), style: mono(context, size: 13)),
                    TextSpan(text: '  ${s.str('fullName')}', style: context.text.titleSmall),
                  ])),
                  if (s.strings('weakTopics').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 4, runSpacing: 4, children: [for (final t in s.strings('weakTopics')) TextPill(t)]),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(formatNumber(s.numOrNull('totalPoints')), style: mono(context, size: 14, weight: FontWeight.w600)),
                Text(formatPercent(s.numOrNull('percent')),
                    style: mono(context, size: 13, weight: FontWeight.w600, color: levelColor(context, rateLevel(s.numOrNull('percent'))))),
              ]),
              IconButton(
                tooltip: 'Öğrenme durumu',
                icon: const Icon(Icons.school_outlined, size: 20),
                onPressed: () => context.push(Uri(path: '/t/courses/${e.courseId}/learning', queryParameters: {'student': s.str('studentNo')}).toString()),
              ),
            ]),
          ),
      ]),
    ]);
  }

  Widget _analysisQuestion(Json q, String? correct, List<String> order) {
    final raw = q['choiceCounts'];
    final counts = raw is Map ? {for (final e in raw.entries) '${e.key}': (e.value as num?)?.toInt() ?? 0} : null;
    final bars = choiceBars(counts, correct, order);
    final meta = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text.rich(TextSpan(children: [
        TextSpan(text: '${q.strOrNull('label') ?? q.integer('position')}. ', style: mono(context, weight: FontWeight.w700)),
        TextSpan(text: questionTypeLabels[q.str('type')] ?? q.str('type'), style: context.text.bodyMedium),
        if (q.strOrNull('topic') != null) TextSpan(text: ' · ${q.str('topic')}', style: context.text.bodySmall),
      ])),
      const SizedBox(height: 2),
      Text('${formatNumber(q.numOrNull('maxPoints'))} puan · ortalama ${formatNumber(q.numOrNull('averagePoints'))}', style: context.text.bodySmall),
      const SizedBox(height: 6),
      RateBar(q.numOrNull('successRate')),
    ]);
    final choices = bars.isEmpty
        ? null
        : Column(children: [
            for (final b in bars)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Semantics(
                  label: '${b.label}${b.correct ? ' (doğru cevap)' : ''}: ${b.count}',
                  child: Row(children: [
                    SizedBox(width: 34, child: Text(b.label, style: mono(context, size: 12, weight: FontWeight.w600, color: b.correct ? context.sis.success : null))),
                    Expanded(child: MiniBar(percent: b.width, color: b.correct ? context.sis.success : context.sis.primary, height: 8)),
                    SizedBox(
                      width: 44,
                      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        Text('${b.count}', style: mono(context, size: 12, color: b.correct ? context.sis.success : null)),
                        if (b.correct) Icon(Icons.check, size: 13, color: context.sis.success),
                      ]),
                    ),
                  ]),
                ),
              ),
          ]);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: context.isCompact || choices == null
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [meta, if (choices != null) ...[const SizedBox(height: 8), choices]])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: meta), const SizedBox(width: 24), Expanded(flex: 2, child: choices)]),
    );
  }
}

/* ---------- pieces ---------- */

class _C {
  const _C(this.child, {this.width, this.flex = 1, this.right = false});
  final Widget child;
  final double? width;
  final int flex;
  final bool right;
}

/// One row of a wide-screen table: fixed-width and flexible cells.
class _TableRow extends StatelessWidget {
  const _TableRow({required this.cells, this.header = false});
  final List<_C> cells;
  final bool header;
  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: header ? 10 : 6),
      child: Row(children: [
        for (final c in cells)
          () {
            final child = Align(alignment: c.right ? Alignment.centerRight : Alignment.centerLeft, child: c.child);
            return c.width != null ? SizedBox(width: c.width, child: child) : Expanded(flex: c.flex, child: child);
          }(),
      ]),
    );
    return header ? DefaultTextStyle.merge(style: context.text.labelMedium!.copyWith(color: context.sis.muted), child: row) : row;
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.note});
  final String label, value, note;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: context.text.bodySmall),
            Text(value, style: mono(context, size: 24, weight: FontWeight.w600)),
            Text(note, style: context.text.bodySmall),
          ]),
        ),
      );
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard(this.q);
  final ExamQuestion q;

  @override
  Widget build(BuildContext context) {
    final hasHtml = hasRichContent(q.html);
    final text = (q.text ?? '').trim();
    final summary = hasHtml ? richSummary(q.html) : (text.isEmpty ? '' : (text.split('\n').first.length > 160 ? text.split('\n').first.substring(0, 160) : text.split('\n').first));
    final hasContent = hasHtml || text.isNotEmpty || (q.explanation ?? '').trim().isNotEmpty || q.options.any((o) => (o.text ?? '').trim().isNotEmpty || (o.rationale ?? '').trim().isNotEmpty);
    final c = context.sis;
    final meta = Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('${q.printed}.', style: mono(context, weight: FontWeight.w700)),
      Text('${questionTypeLabels[q.type] ?? q.type}${q.isChoice ? ' (${q.letters.join('/')})' : ''} · ${formatNumber(q.maxPoints)} puan', style: context.text.bodySmall),
      if ((q.correctChoice ?? '').isNotEmpty) Pill('Anahtar: ${q.correctChoice}', tone: Tone.success),
      if (q.poolQuestionId != null) Text('Havuz #${q.poolQuestionId}', style: context.text.bodySmall),
    ]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          meta,
          if (hasContent)
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 6),
                dense: true,
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                title: Text(summary.isEmpty ? 'Soru içeriği' : summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium!.copyWith(color: c.muted)),
                children: [
                  QuestionContent(html: q.html, text: q.text),
                  if (q.options.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final o in q.options)
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: o.letter == q.correctChoice ? c.successSoft : null,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: o.letter == q.correctChoice ? c.success : c.line),
                        ),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: 24, child: Text(o.letter, style: mono(context, weight: FontWeight.w700))),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text((o.text ?? '').isEmpty ? '—' : o.text!, style: context.text.bodyMedium),
                              if ((o.rationale ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(o.rationale!, style: context.text.bodySmall)),
                            ]),
                          ),
                          if (o.letter == q.correctChoice) const Pill('doğru', tone: Tone.success),
                        ]),
                      ),
                  ],
                  if ((q.explanation ?? '').isNotEmpty)
                    AccentBox(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      barWidth: 3,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Cevap açıklaması:', style: context.text.labelMedium),
                        Text(q.explanation!, style: context.text.bodyMedium),
                      ]),
                    ),
                ],
              ),
            ),
          if (q.topics.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: TopicChips(q.topics)),
        ]),
      ),
    );
  }
}

TextStyle _axisStyle(BuildContext context) => mono(context, size: 10, weight: FontWeight.w400, color: context.sis.muted);

/// Students per tenth of the exam total (0–10 %, …, 90–100 %).
class _ScoreDistribution extends StatelessWidget {
  const _ScoreDistribution({required this.percents});
  final List<double?> percents;

  @override
  Widget build(BuildContext context) {
    final buckets = List.filled(10, 0);
    for (final p in percents) {
      if (p == null) continue;
      buckets[(p * 10).floor().clamp(0, 9)]++;
    }
    final max = buckets.fold<int>(0, (a, b) => a > b ? a : b);
    if (max == 0) return Text('Puanı hesaplanabilen sonuç yok.', style: context.text.bodySmall);
    final c = context.sis;
    Color color(int i) => i < 5 ? c.danger : (i < 7 ? c.warning : c.success);
    return SizedBox(
      height: 200,
      child: BarChart(BarChartData(
        maxY: (max + 1).toDouble(),
        alignment: BarChartAlignment.spaceAround,
        gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1)),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: max <= 5 ? 1 : (max / 4).ceilToDouble(),
              getTitlesWidget: (v, meta) => v == meta.max ? const SizedBox.shrink() : SideTitleWidget(meta: meta, child: Text('${v.toInt()}', style: _axisStyle(context))),
            ),
          ),
          bottomTitles: AxisTitles(
            axisNameWidget: Text('Yüzde aralığı (alt sınır)', style: context.text.bodySmall),
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, child: Text('${v.toInt() * 10}', style: _axisStyle(context))),
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => c.ink,
            getTooltipItem: (group, _, rod, _) =>
                BarTooltipItem('%${group.x * 10}–${group.x * 10 + 10}: ${rod.toY.toInt()} öğrenci', TextStyle(color: c.surface, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ),
        barGroups: [
          for (var i = 0; i < 10; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(toY: buckets[i].toDouble(), color: color(i), width: 16, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
            ]),
        ],
      )),
    );
  }
}

/// Success rate of every question as a bar (red / amber / green by level); scrolls sideways for long exams.
class _QuestionSuccessChart extends StatelessWidget {
  const _QuestionSuccessChart({required this.questions});
  final List<Json> questions;

  @override
  Widget build(BuildContext context) {
    if (questions.isEmpty) return Text('Soru yok.', style: context.text.bodySmall);
    final c = context.sis;
    final every = questions.length > 40 ? 5 : (questions.length > 20 ? 2 : 1);
    final chart = BarChart(BarChartData(
      maxY: 100,
      alignment: BarChartAlignment.spaceAround,
      gridData: FlGridData(drawVerticalLine: false, horizontalInterval: 25, getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1)),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 32,
            interval: 25,
            getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, child: Text('%${v.toInt()}', style: _axisStyle(context))),
          ),
        ),
        bottomTitles: AxisTitles(
          axisNameWidget: Text('Soru', style: context.text.bodySmall),
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 22,
            getTitlesWidget: (v, meta) {
              final i = v.toInt();
              if (i < 0 || i >= questions.length || i % every != 0) return const SizedBox.shrink();
              return SideTitleWidget(meta: meta, child: Text(questions[i].strOrNull('label') ?? '${questions[i].integer('position')}', style: _axisStyle(context)));
            },
          ),
        ),
      ),
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipColor: (_) => c.ink,
          getTooltipItem: (group, _, rod, _) {
            final q = questions[group.x];
            return BarTooltipItem('Soru ${q.strOrNull('label') ?? q.integer('position')}: ${formatPercent(q.numOrNull('successRate'))}',
                TextStyle(color: c.surface, fontSize: 12, fontWeight: FontWeight.w600));
          },
        ),
      ),
      barGroups: [
        for (var i = 0; i < questions.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: barWidth(questions[i].numOrNull('successRate')).toDouble(),
              color: levelColor(context, rateLevel(questions[i].numOrNull('successRate'))),
              width: questions.length > 30 ? 6 : 10,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
            ),
          ]),
      ],
    ));
    return SizedBox(
      height: 200,
      child: LayoutBuilder(builder: (context, box) {
        final needed = questions.length * 14.0 + 40;
        if (needed <= box.maxWidth) return chart;
        return SingleChildScrollView(scrollDirection: Axis.horizontal, child: SizedBox(width: needed, child: chart));
      }),
    );
  }
}

/// "Results are out" mail to the students who have a result and an e-mail address.
class _NotifyForm extends StatefulWidget {
  const _NotifyForm({required this.exam, required this.results, required this.withEmail, required this.onSent});
  final Exam exam;
  final int results, withEmail;
  final Future<void> Function() onSent;
  @override
  State<_NotifyForm> createState() => _NotifyFormState();
}

class _NotifyFormState extends State<_NotifyForm> {
  final _message = TextEditingController();
  bool _report = true;
  bool _busy = false;
  String? _result;
  bool _failed = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final ok = await confirmDialog(context,
        title: 'E-posta gönderilsin mi?', message: '${widget.withEmail} öğrenciye "${widget.exam.title}" sonuç e-postası gönderilsin mi?', confirmLabel: 'Gönder');
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final text = _message.text.trim();
      final r = await notifyExam(widget.exam.id, message: text.isEmpty ? null : text, includeReport: _report);
      await widget.onSent();
      if (!mounted) return;
      setState(() {
        _failed = false;
        _result = '${r.integer('sent')} öğrenciye gönderildi; ${r.integer('withoutEmail')} öğrencinin e-postası yok.';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _result = errorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(
          'Sonucu girilmiş ${widget.results} öğrenciden ${widget.withEmail} tanesinin e-posta adresi var; e-postası olmayanlara gönderilmez. '
          'Her öğrenciye puanı ve değerlendirme sayfasının bağlantısı gider.',
          style: context.text.bodySmall,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _message,
          maxLines: 3,
          maxLength: 4000,
          decoration: const InputDecoration(labelText: 'Not (isteğe bağlı)', hintText: 'Örn. Sınav kağıtlarınızı ofis saatinde görebilirsiniz.', alignLabelWithHint: true),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _report,
          onChanged: (v) => setState(() => _report = v ?? true),
          title: Text('Sınav dökümünü e-postaya ekle (her soru: verilen cevap, doğru cevap, durum, puan)', style: context.text.bodyMedium),
        ),
        if (_result != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Notice(_result!, tone: _failed ? Tone.danger : Tone.success)),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
          const SizedBox(width: 8),
          FilledButton(onPressed: _busy || widget.withEmail == 0 ? null : _send, child: Text(_busy ? 'Gönderiliyor…' : 'Gönder (${widget.withEmail})')),
        ]),
      ]);
}
