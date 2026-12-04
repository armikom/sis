import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'course_notes.dart';
import 'detail_logic.dart';
import 'exam_api.dart';
import 'exam_widgets.dart';
import 'memory_logic.dart';
import 'models.dart' show Json;

/// Learning state of a course from its exams (docs/11-EXAMS.md §4.4): exams, success per topic with the weak
/// students of each, students with their weak topics and one student's history. `?student=` opens a student.
/// The staff notes of the course ("Hoca notları", course memory) are listed here too, and per student in the detail.
class CourseLearningPage extends StatefulWidget {
  const CourseLearningPage({super.key, required this.courseId, this.student});
  final int courseId;
  final String? student;
  @override
  State<CourseLearningPage> createState() => _CourseLearningPageState();
}

class _CourseLearningPageState extends State<CourseLearningPage> {
  Json? _course;
  Json? _data;
  String? _error;
  String _query = '';
  String? _openTopic;
  String? _copied;

  String? _student;
  Json? _detail;
  String? _detailError;
  int _detailSeq = 0;
  final _detailKey = GlobalKey();

  List<CourseNote>? _notes;
  String? _notesError;

  int get id => widget.courseId;

  @override
  void initState() {
    super.initState();
    _load();
    _applyStudent(widget.student);
  }

  @override
  void didUpdateWidget(CourseLearningPage old) {
    super.didUpdateWidget(old);
    if (old.student != widget.student) _applyStudent(widget.student);
  }

  Future<void> _load() async {
    try {
      final both = await Future.wait([fetchCourse(id), fetchCourseLearning(id)]);
      if (!mounted) return;
      setState(() {
        _course = both[0];
        _data = both[1];
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    await _loadNotes();
  }

  Future<void> _loadNotes() async {
    try {
      final notes = await fetchCourseNotes(id);
      if (mounted) {
        setState(() {
          _notes = notes;
          _notesError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _notesError = errorText(e));
    }
  }

  NoteOptions _noteOptions() {
    final d = _data;
    return NoteOptions(
      topics: learningTopicLabels(d),
      students: [for (final s in d?.list('students') ?? const <Json>[]) (s.str('studentNo'), s.str('fullName'))],
      exams: [for (final e in d?.list('exams') ?? const <Json>[]) (e.integer('id'), e.str('title'))],
    );
  }

  Future<void> _addNote({String? studentNo}) async {
    final saved = await showNoteForm(context, courseId: id, initial: NoteRequest(body: '', studentNo: studentNo), options: _noteOptions());
    if (saved == null || !mounted) return;
    setState(() => _notes = sortNotes([saved, ...?_notes]));
    showToast(context, 'Not eklendi.');
  }

  Future<void> _editNote(CourseNote n) async {
    final saved = await showNoteForm(context, courseId: id, note: n, options: _noteOptions());
    if (saved == null || !mounted) return;
    setState(() => _notes = [for (final x in _notes ?? const <CourseNote>[]) x.id == saved.id ? saved : x]);
    showToast(context, 'Not kaydedildi.');
  }

  Future<void> _deleteNote(CourseNote n) async {
    if (await confirmDeleteNote(context, n) && mounted) setState(() => _notes = [for (final x in _notes ?? const <CourseNote>[]) if (x.id != n.id) x]);
  }

  void _openNoteStudent(String no) {
    if (_student != no) _select(no);
    _scrollToDetail();
  }

  /// The notes list with its loading / error state; [studentNo] narrows it to one student.
  Widget _notesBody({String? studentNo}) {
    final notes = _notes;
    if (notes == null) {
      return _notesError != null
          ? Notice('Notlar yüklenemedi: $_notesError', tone: Tone.danger, action: TextButton(onPressed: _loadNotes, child: const Text('Tekrar dene')))
          : const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
    }
    return NotesList(
      key: ValueKey('notes-${studentNo ?? 'all'}'),
      notes: notesOf(notes, studentNo),
      showStudent: studentNo == null,
      emptyText: studentNo == null ? 'Henüz not yok. Derste fark ettiklerinizi (zorlanılan konular, öğrenci durumu, sınav yorumları) buraya yazın.' : 'Bu öğrenci için not yok.',
      onEdit: _editNote,
      onDelete: _deleteNote,
      onStudent: _openNoteStudent,
      onExam: (examId) => context.push('/t/exams/$examId'),
    );
  }

  Widget _notesSection() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Expanded(child: Eyebrow('Hoca notları')),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: OutlinedButton.icon(onPressed: _data == null ? null : () => _addNote(), icon: const Icon(Icons.add, size: 18), label: const Text('Not ekle')),
            ),
          ]),
        ),
        _notesBody(),
      ]);

  void _applyStudent(String? raw) {
    final no = (raw ?? '').trim().isEmpty ? null : raw!.trim();
    if (no == _student) return;
    _student = no;
    _detail = null;
    _detailError = null;
    if (no != null) _loadDetail(no);
  }

  Future<void> _loadDetail(String no) async {
    final seq = ++_detailSeq;
    try {
      final d = await fetchStudentLearning(id, no);
      if (mounted && seq == _detailSeq) setState(() => _detail = d);
    } catch (e) {
      if (mounted && seq == _detailSeq) setState(() => _detailError = errorText(e));
    }
  }

  /// Opens a student's detail (or closes it when it is the open one); the URL carries the choice.
  void _select(String? no) {
    final next = no != null && _student != no ? no : null;
    setState(() => _applyStudent(next));
    context.replace(Uri(path: '/t/courses/$id/learning', queryParameters: next == null ? null : {'student': next}).toString());
    if (next != null) _scrollToDetail();
  }

  void _scrollToDetail() {
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      final c = _detailKey.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.05);
    });
  }

  Future<void> _copyNumbers(String topic, List<Json> students) async {
    await copyToClipboard(context, studentNumbersText(students.map((s) => s.str('studentNo'))), message: '${students.length} numara kopyalandı');
    if (mounted) setState(() => _copied = topic);
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final name = _course?.str('name') ?? '';
    return PageScaffold(
      title: 'Öğrenme durumu',
      subtitle: _course == null ? null : '${_course!.str('code')} · $name',
      backTo: '/t/courses/$id',
      maxWidth: 1080,
      onRefresh: _load,
      child: d == null
          ? (_error != null
              ? ErrorView(
                  message: _error!,
                  onRetry: () {
                    setState(() => _error = null);
                    _load();
                  })
              : const LoadingView())
          : _content(d),
    );
  }

  Widget _content(Json d) {
    final exams = d.list('exams');
    final topics = sortByRateAsc(d.list('topics'), (t) => t.numOrNull('successRate'));
    final allStudents = d.list('students');
    final students = filterLearningStudents(allStudents, _query);
    if (exams.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Eyebrow('Sınavlar'),
        SectionCard(
          child: EmptyView(
            message: 'Bu derste henüz sınav yok.\nSınav oluşturup sonuçları girdikten sonra konu ve öğrenci bazında öğrenme durumu burada görünür.',
            icon: Icons.quiz_outlined,
            action: FilledButton(onPressed: () => context.push(Uri(path: '/t/exams/new', queryParameters: {'courseId': '$id'}).toString()), child: const Text('Yeni sınav')),
          ),
        ),
        _notesSection(),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Eyebrow('Sınavlar'),
      AutoGrid(minItemWidth: 230, children: [
        for (final e in exams)
          Card(
            child: InkWell(
              onTap: () => context.push('/t/exams/${e.integer('id')}'),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.str('title'), style: context.text.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text('${formatExamDate(e.strOrNull('examDate'))} · ${e.integer('resultCount')} sonuç', style: context.text.bodySmall),
                  const SizedBox(height: 6),
                  Text(
                    'Ortalama: ${e.numOrNull('averagePoints') == null ? '—' : '${formatNumber(e.numOrNull('averagePoints'))} / ${formatNumber(e.numOrNull('totalPoints'))}'}',
                    style: mono(context, size: 13),
                  ),
                ]),
              ),
            ),
          ),
      ]),
      _notesSection(),
      if (topics.isEmpty && allStudents.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Notice('Henüz analiz edilecek sonuç yok. Konu analizi için sorulara konu eklemeyi unutmayın.', tone: Tone.warning),
        ),
      const Eyebrow('Konular'),
      if (topics.isEmpty)
        const Notice('Konu analizi için sınav sorularına konu (kazanım) ekleyin.', tone: Tone.warning)
      else ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Bir konuya dokunarak o konuda zayıf (<%50) öğrencileri görün; takviye dersi için numaraları kopyalayın.', style: context.text.bodySmall),
        ),
        for (final t in topics) _topicCard(t),
      ],
      const Eyebrow('Öğrenciler'),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: TextField(
          decoration: const InputDecoration(hintText: 'Numara veya ad ara', prefixIcon: Icon(Icons.search, size: 20), isDense: true),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      const SizedBox(height: 10),
      if (students.isEmpty)
        const EmptyView(message: 'Eşleşen öğrenci yok.', icon: Icons.search_off)
      else
        ListCard(children: [for (final s in students) _studentRow(s)]),
      if (_student != null) Padding(key: _detailKey, padding: const EdgeInsets.only(top: 20), child: _detailCard()),
    ]);
  }

  Widget _topicCard(Json t) {
    final topic = t.str('topic');
    final open = _openTopic == topic;
    final weak = t.list('weakStudents');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() {
            _openTopic = open ? null : topic;
            _copied = null;
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(open ? Icons.expand_more : Icons.chevron_right, color: context.sis.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(topic, style: context.text.titleSmall),
                  const SizedBox(height: 6),
                  RateBar(t.numOrNull('successRate')),
                  const SizedBox(height: 4),
                  Text('${t.integer('questionCount')} soru · ${weak.length} zayıf öğrenci', style: context.text.bodySmall),
                ]),
              ),
            ]),
          ),
        ),
        if (open) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: weak.isEmpty
                ? Text('Bu konuda zayıf öğrenci yok.', style: context.text.bodySmall)
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      OutlinedButton.icon(onPressed: () => _copyNumbers(topic, weak), icon: const Icon(Icons.copy, size: 16), label: const Text('Numaraları kopyala')),
                      if (_copied == topic) Text('${weak.length} numara kopyalandı', style: context.text.bodySmall!.copyWith(color: context.sis.success)),
                    ]),
                    const SizedBox(height: 6),
                    for (final w in weak)
                      InkWell(
                        onTap: () {
                          if (_student != w.str('studentNo')) _select(w.str('studentNo'));
                          _scrollToDetail();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            SizedBox(width: 110, child: Text(w.str('studentNo'), style: mono(context, size: 13))),
                            Expanded(child: Text(w.str('fullName').isEmpty ? '—' : w.str('fullName'), style: context.text.bodyMedium!.copyWith(color: context.sis.primary))),
                            Text(formatPercent(w.numOrNull('successRate')),
                                style: mono(context, size: 13, weight: FontWeight.w600, color: levelColor(context, rateLevel(w.numOrNull('successRate'))))),
                          ]),
                        ),
                      ),
                  ]),
          ),
        ],
      ]),
    );
  }

  Widget _studentRow(Json s) {
    final no = s.str('studentNo');
    final selected = _student == no;
    final weak = s.strings('weakTopics');
    return Material(
      color: selected ? context.sis.primarySoft : Colors.transparent,
      child: InkWell(
        onTap: () => _select(no),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [
                  TextSpan(text: no, style: mono(context, size: 13)),
                  TextSpan(text: '  ${s.str('fullName')}', style: context.text.titleSmall),
                ])),
                const SizedBox(height: 2),
                Text('${s.integer('examCount')} sınav', style: context.text.bodySmall),
                if (weak.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(spacing: 4, runSpacing: 4, children: [for (final t in weak) TextPill(t)]),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            Text(formatPercent(s.numOrNull('percent')), style: mono(context, size: 14, weight: FontWeight.w600, color: levelColor(context, rateLevel(s.numOrNull('percent'))))),
            const SizedBox(width: 8),
            Icon(selected ? Icons.expand_less : Icons.chevron_right, color: context.sis.muted, size: 20),
          ]),
        ),
      ),
    );
  }

  Widget _detailCard() {
    final s = _detail;
    return SectionCard(
      title: s?.str('fullName').isNotEmpty == true ? s!.str('fullName') : 'Öğrenci',
      subtitle: _student,
      trailing: TextButton(onPressed: () => _select(null), child: const Text('Kapat')),
      child: s == null
          ? (_detailError != null ? Notice(_detailError!, tone: Tone.danger) : const LoadingView())
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Sınav geçmişi', style: context.text.titleSmall),
              const SizedBox(height: 6),
              if (s.list('exams').isEmpty)
                Text('Bu öğrenci için sonuç yok.', style: context.text.bodySmall)
              else
                for (final e in s.list('exams'))
                  InkWell(
                    onTap: () => context.push('/t/exams/${e.integer('examId')}'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text(e.str('title'), style: context.text.bodyMedium!.copyWith(color: context.sis.primary, fontWeight: FontWeight.w600)),
                              if (!e.flag('complete')) const Pill('Eksik', tone: Tone.warning),
                            ]),
                            Text(formatExamDate(e.strOrNull('examDate')), style: context.text.bodySmall),
                          ]),
                        ),
                        Text('${formatNumber(e.numOrNull('totalPoints'))} / ${formatNumber(e.numOrNull('maxPoints'))}', style: mono(context, size: 13)),
                        SizedBox(
                          width: 52,
                          child: Text(formatPercent(e.numOrNull('percent')),
                              textAlign: TextAlign.right, style: mono(context, size: 13, weight: FontWeight.w600, color: levelColor(context, rateLevel(e.numOrNull('percent'))))),
                        ),
                      ]),
                    ),
                  ),
              const Divider(height: 28),
              Text('Konu başarıları', style: context.text.titleSmall),
              const SizedBox(height: 6),
              if (s.list('topics').isEmpty)
                Text('Konu verisi yok.', style: context.text.bodySmall)
              else
                for (final t in sortByRateAsc(s.list('topics'), (t) => t.numOrNull('successRate')))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: Text(t.str('topic'), style: context.text.bodyMedium)),
                        if (rateLevel(t.numOrNull('successRate')) == RateLevel.danger) const Pill('Zayıf', tone: Tone.danger),
                      ]),
                      const SizedBox(height: 4),
                      RateBar(t.numOrNull('successRate')),
                      Text('${t.integer('questionCount')} soru · ${formatNumber(t.numOrNull('earnedPoints'))} / ${formatNumber(t.numOrNull('maxPoints'))} puan', style: context.text.bodySmall),
                    ]),
                  ),
              const Divider(height: 28),
              Text('Kaçırılan sorular', style: context.text.titleSmall),
              const SizedBox(height: 6),
              if (s.list('missedQuestions').isEmpty)
                Text('Kaçırılan soru yok.', style: context.text.bodySmall)
              else
                for (final m in s.list('missedQuestions'))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(text: m.str('examTitle'), style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w600)),
                            TextSpan(text: ' · Soru ${m.strOrNull('label') ?? m.integer('position')}', style: mono(context, size: 13)),
                            if (m.strOrNull('topic') != null) TextSpan(text: ' · ${m.str('topic')}', style: context.text.bodySmall),
                          ])),
                        ),
                        Text('${formatNumber(m.numOrNull('points'))} / ${formatNumber(m.numOrNull('maxPoints'))}', style: mono(context, size: 13)),
                      ]),
                      if ((m.strOrNull('text') ?? '').trim().isNotEmpty)
                        Padding(padding: const EdgeInsets.only(top: 2), child: Text(m.str('text'), maxLines: 4, overflow: TextOverflow.ellipsis, style: context.text.bodySmall)),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('Cevap: ${(m.strOrNull('answer') ?? '').isEmpty ? 'Boş' : m.str('answer')} · Doğru: ${m.strOrNull('correctChoice') ?? '—'}', style: mono(context, size: 12, color: context.sis.muted)),
                      ),
                    ]),
                  ),
              const Divider(height: 28),
              Row(children: [
                Expanded(child: Text('Hoca notları', style: context.text.titleSmall)),
                TextButton.icon(onPressed: () => _addNote(studentNo: _student), icon: const Icon(Icons.add, size: 18), label: const Text('Not ekle')),
              ]),
              const SizedBox(height: 4),
              _notesBody(studentNo: _student),
            ]),
    );
  }
}
