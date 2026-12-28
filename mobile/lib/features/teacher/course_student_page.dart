import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'common.dart';
import 'course_student_logic.dart';

enum _Tab { attendance, exams, pool }

const _stateLabels = <String, String>{'PRESENT': 'Katıldı', 'PENDING': 'İnceleme bekliyor', 'REJECTED': 'Reddedildi', 'EXCUSED': 'İzinli', 'ABSENT': 'Katılmadı'};
const _stateTones = <String, Tone>{'PRESENT': Tone.success, 'PENDING': Tone.warning, 'REJECTED': Tone.danger, 'EXCUSED': Tone.info, 'ABSENT': Tone.danger};
const _sourceLabels = <String, String>{'CHECKIN': 'QR', 'MANUAL': 'Manuel'};
const _poolStatus = <String, (String, Tone)>{
  'PENDING': ('Onay bekliyor', Tone.warning),
  'NEEDS_REVISION': ('Düzeltme istendi', Tone.warning),
  'APPROVED': ('Onaylandı', Tone.success),
  'REJECTED': ('Reddedildi', Tone.danger),
};

/// `/t/courses/:id/students/:personId` — staff: one student of a course; attendance, exam history and
/// question-pool activity on one page.
class CourseStudentPage extends StatefulWidget {
  const CourseStudentPage({super.key, required this.courseId, required this.personId});
  final int courseId, personId;
  @override
  State<CourseStudentPage> createState() => _CourseStudentPageState();
}

class _CourseStudentPageState extends State<CourseStudentPage> {
  Json? _course, _student, _learning, _pool;
  String _error = '', _learningError = '', _poolError = '';
  _Tab _tab = _Tab.attendance;

  int get courseId => widget.courseId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool get _showAttendance => (_course?.flag('attendanceEnabled', true) ?? true) || (_student?.list('attendance').isNotEmpty ?? false);

  Future<void> _load() async {
    setState(() {
      _error = _learningError = _poolError = '';
      _student = _learning = _pool = null;
    });
    final Json course, student;
    try {
      [course, student] = await Future.wait([api.getMap('/api/courses/$courseId'), api.getMap('/api/courses/$courseId/students/${widget.personId}')]);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
      return;
    }
    if (!mounted) return;
    setState(() {
      _course = course;
      _student = student;
      if (!_showAttendance) _tab = _Tab.exams;
    });

    final studentNo = student.strOrNull('studentNo');
    final tasks = <Future<void>>[];
    if (studentNo != null && studentNo.isNotEmpty) {
      tasks.add(api.getMap('/api/courses/$courseId/learning/students/${Uri.encodeComponent(studentNo)}').then((l) {
        if (mounted) setState(() => _learning = l);
      }).catchError((Object e) {
        if (mounted) setState(() => _learningError = errorText(e));
      }));
    } else {
      _learning = {'courseId': courseId, 'studentNo': '', 'fullName': student.str('fullName'), 'exams': <dynamic>[], 'topics': <dynamic>[], 'missedQuestions': <dynamic>[]};
    }
    if (course.flag('poolEnabled')) {
      tasks.add(api.getMap('/api/pool/courses/$courseId/staff/students/${widget.personId}').then((p) {
        if (mounted) setState(() => _pool = p);
      }).catchError((Object e) {
        if (mounted) setState(() => _poolError = errorText(e));
      }));
    }
    await Future.wait(tasks);
  }

  @override
  Widget build(BuildContext context) {
    final s = _student;
    final back = '/t/courses/$courseId';
    if (s == null) {
      return PageScaffold(
        title: 'Öğrenci',
        backTo: back,
        child: _error.isEmpty ? const LoadingView() : ErrorView(message: _error, onRetry: _load),
      );
    }
    final attRows = s.list('attendance');
    final att = attendanceSummary(attRows);
    final learning = _learning;
    final examRate = learning == null ? null : examOverall(learning.list('exams'));
    final pool = _pool;
    final poolSum = pool == null ? null : poolSummary(pool);
    final poolEnabled = _course?.flag('poolEnabled') ?? false;
    final initials = s.str('fullName').trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w.substring(0, 1)).join().toUpperCase();
    final email = s.strOrNull('email');
    final c = context.sis;

    Widget tile(_Tab tab, String label, String value, Tone tone, String caption) {
      final active = _tab == tab;
      return Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: active ? c.primary : c.line, width: active ? 1.6 : 1)),
        child: InkWell(
          onTap: () => setState(() => _tab = tab),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label.toUpperCase(), style: context.text.labelSmall),
              const SizedBox(height: 4),
              Text(value, style: mono(context, size: 26, weight: FontWeight.w600, color: tone == Tone.neutral ? c.ink : toneColors(context, tone).$1)),
              const SizedBox(height: 2),
              Text(caption, style: context.text.bodySmall),
            ]),
          ),
        ),
      );
    }

    return PageScaffold(
      title: s.str('fullName'),
      subtitle: '${_course?.str('code') ?? ''} · Öğrenci',
      backTo: back,
      maxWidth: 1100,
      onRefresh: _load,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.primarySoft, shape: BoxShape.circle),
                child: Text(initials, style: context.text.titleLarge!.copyWith(color: c.primary)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(s.str('fullName'), style: context.text.titleLarge),
                    if (!s.flag('active', true)) const Pill('Pasif', tone: Tone.warning),
                  ]),
                  const SizedBox(height: 4),
                  Wrap(spacing: 16, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (s.str('studentNo').isNotEmpty) Text(s.str('studentNo'), style: mono(context, size: 13.5)),
                    if (email != null && email.isNotEmpty)
                      InkWell(
                        onTap: () => launchUrl(Uri(scheme: 'mailto', path: email)),
                        child: Text(email, style: context.text.bodySmall!.copyWith(color: c.primary)),
                      ),
                    Text('Takma ad: ${s.str('nickname')}', style: context.text.bodySmall),
                    Text('Son giriş: ${s.date('lastLoginAt') == null ? 'hiç giriş yapmadı' : fmtDateTime(s.date('lastLoginAt'))}', style: context.text.bodySmall),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
        if (s.flag('active', true)) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Tooltip(
              message: 'SIS\'i bu öğrencinin gördüğü gibi açar. Yalnızca bakabilirsiniz, onun adına işlem yapılmaz.',
              child: BusyButton(
                outlined: true,
                icon: Icons.visibility_outlined,
                label: 'Öğrenci olarak gör',
                onPressed: () async {
                  final router = GoRouter.of(context);
                  final me = await guard(context, () => auth.viewAs(courseId, widget.personId));
                  if (me != null) router.go('/courses/$courseId');
                },
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        AutoGrid(minItemWidth: 200, gap: 12, children: [
          if (_showAttendance)
            tile(
              _Tab.attendance,
              'Devam',
              fmtPercent(att.rate),
              rateTone(att.rate),
              '${att.total} yoklamanın ${att.present} tanesine katıldı'
                  '${att.pending > 0 ? ' · ${att.pending} inceleme bekliyor' : ''}'
                  '${att.excused > 0 ? ' · ${att.excused} izinli' : ''}',
            ),
          if (learning != null)
            tile(_Tab.exams, 'Sınavlar', fmtPercent(examRate), rateTone(examRate), '${learning.list('exams').length} sınav sonucu')
          else
            tile(_Tab.exams, 'Sınavlar', '—', Tone.neutral, _learningError.isEmpty ? 'Yükleniyor…' : _learningError),
          if (poolEnabled)
            if (poolSum != null)
              tile(_Tab.pool, 'Soru bankası', '${poolSum.written} soru', Tone.neutral,
                  '${poolSum.approved} onaylı · ${poolSum.attempts} cevap (${fmtPercent(poolSum.rate)} doğru)')
            else
              tile(_Tab.pool, 'Soru bankası', '—', Tone.neutral, _poolError.isEmpty ? 'Yükleniyor…' : _poolError),
        ]),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<_Tab>(
            showSelectedIcon: false,
            segments: [
              if (_showAttendance) const ButtonSegment(value: _Tab.attendance, label: Text('Devam')),
              const ButtonSegment(value: _Tab.exams, label: Text('Sınavlar')),
              if (poolEnabled) const ButtonSegment(value: _Tab.pool, label: Text('Soru bankası')),
            ],
            selected: {_tab},
            onSelectionChanged: (v) => setState(() => _tab = v.first),
          ),
        ),
        const SizedBox(height: 14),
        ...switch (_tab) {
          _Tab.attendance => _attendance(attRows, att),
          _Tab.exams => _exams(learning),
          _Tab.pool => _poolTab(pool, s.integer('personId')),
        },
      ]),
    );
  }

  /* ---------- attendance ---------- */

  List<Widget> _attendance(List<Json> rows, AttendanceSummary att) {
    if (rows.isEmpty) return const [EmptyView(message: 'Henüz yoklama yapılmadı.', icon: Icons.event_busy_outlined)];
    Widget statePill(Json a) => Pill(_stateLabels[a.str('state')] ?? a.str('state'), tone: _stateTones[a.str('state')] ?? Tone.neutral);
    String source(Json a) => a.strOrNull('source') == null ? '—' : (_sourceLabels[a.str('source')] ?? a.str('source'));
    Widget details(Json a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (a.strings('flags').isNotEmpty) Wrap(spacing: 4, runSpacing: 4, children: [for (final f in a.strings('flags')) FlagPill(f)]),
          if (a.str('teacherNote').isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 2), child: Text('“${a.str('teacherNote')}”', style: context.text.bodySmall!.copyWith(fontStyle: FontStyle.italic))),
        ]);
    void open(Json a) => context.push('/t/sessions/${a.integer('sessionId')}');
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          [
            '${att.present} katıldı',
            '${att.absent} katılmadı',
            if (att.pending > 0) '${att.pending} inceleme bekliyor',
            if (att.rejected > 0) '${att.rejected} reddedildi',
            if (att.excused > 0) '${att.excused} izinli',
          ].join(' · '),
          style: context.text.bodySmall,
        ),
      ),
      if (context.isCompact)
        ListCard(children: [
          for (final a in rows)
            RowTile(
              title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(a.str('title')),
                if (a.str('sessionStatus') == 'OPEN') const Pill('Açık', tone: Tone.info),
              ]),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${fmtDateTime(a.date('date'))}${a.strOrNull('source') == null ? '' : ' · ${source(a)}'}${a.date('checkedInAt') == null ? '' : ' ${fmtTime(a.date('checkedInAt'))}'}'),
                details(a),
              ]),
              trailing: statePill(a),
              onTap: () => open(a),
            ),
        ])
      else
        TableCard(
          columns: const ['Tarih', 'Oturum', 'Durum', 'Kaynak', 'Ayrıntı'],
          rows: [
            for (final a in rows)
              [
                Text(fmtDateTime(a.date('date'))),
                InkWell(
                  onTap: () => open(a),
                  child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(a.str('title'), style: TextStyle(color: context.sis.primary, fontWeight: FontWeight.w500)),
                    if (a.str('sessionStatus') == 'OPEN') const Pill('Açık', tone: Tone.info),
                  ]),
                ),
                Align(alignment: Alignment.centerLeft, child: statePill(a)),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(source(a)),
                  if (a.date('checkedInAt') != null) Text(fmtTime(a.date('checkedInAt')), style: context.text.bodySmall),
                ]),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: details(a)),
              ],
          ],
        ),
    ];
  }

  /* ---------- exams ---------- */

  List<Widget> _exams(Json? l) {
    if (l == null) return [_learningError.isEmpty ? const LoadingView() : Notice(_learningError, tone: Tone.danger)];
    final exams = l.list('exams');
    if (exams.isEmpty) return const [EmptyView(message: 'Bu öğrenci için sınav sonucu yok.', icon: Icons.assignment_outlined)];
    final topics = sortByRateAsc(l.list('topics'), (t) => t.numOrNull('successRate'));
    final missed = l.list('missedQuestions');
    String points(Json j, String a, String b) => '${fmtNum(j.numOrNull(a))} / ${fmtNum(j.numOrNull(b))}';
    final compact = context.isCompact;
    return [
      const Eyebrow('Sınav geçmişi'),
      if (compact)
        ListCard(children: [
          for (final e in exams)
            RowTile(
              title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(e.str('title')),
                if (!e.flag('complete', true)) const Pill('Eksik', tone: Tone.warning),
              ]),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${fmtDay(e.strOrNull('examDate'))} · ${points(e, 'totalPoints', 'maxPoints')}', style: mono(context, size: 12.5, color: context.sis.muted)),
                const SizedBox(height: 4),
                RateBar(e.numOrNull('percent')),
              ]),
              onTap: () => context.push('/t/exams/${e.integer('examId')}'),
            ),
        ])
      else
        TableCard(columns: const ['Sınav', 'Tarih', 'Puan', 'Başarı'], rows: [
          for (final e in exams)
            [
              InkWell(
                onTap: () => context.push('/t/exams/${e.integer('examId')}'),
                child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(e.str('title'), style: TextStyle(color: context.sis.primary, fontWeight: FontWeight.w500)),
                  if (!e.flag('complete', true)) const Pill('Eksik', tone: Tone.warning),
                ]),
              ),
              Text(fmtDay(e.strOrNull('examDate'))),
              Text(points(e, 'totalPoints', 'maxPoints'), style: mono(context, size: 13.5)),
              RateBar(e.numOrNull('percent')),
            ],
        ]),
      const Eyebrow('Konu başarıları'),
      if (topics.isEmpty)
        Text('Konu verisi yok.', style: context.text.bodySmall)
      else if (compact)
        ListCard(children: [
          for (final t in topics)
            RowTile(
              dense: true,
              title: Text(t.str('topic')),
              subtitle: Text('${t.integer('questionCount')} soru · ${points(t, 'earnedPoints', 'maxPoints')} puan'),
              trailing: RateBar(t.numOrNull('successRate'), width: 56),
            ),
        ])
      else
        TableCard(columns: const ['Konu', 'Başarı', 'Soru', 'Puan'], rows: [
          for (final t in topics)
            [
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Text(t.str('topic'))),
              RateBar(t.numOrNull('successRate')),
              Text('${t.integer('questionCount')}', style: mono(context, size: 13.5)),
              Text(points(t, 'earnedPoints', 'maxPoints'), style: mono(context, size: 13.5)),
            ],
        ]),
      Eyebrow('Kaçırılan sorular (${missed.length})'),
      if (missed.isEmpty)
        Text('Kaçırılan soru yok.', style: context.text.bodySmall)
      else if (compact)
        ListCard(children: [
          for (final q in missed)
            RowTile(
              dense: true,
              title: Text('${q.str('examTitle')} · ${q.strOrNull('label') ?? q.integer('position')}'),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (q.str('text').isNotEmpty) Text(q.str('text'), maxLines: 3, overflow: TextOverflow.ellipsis),
                Text('${q.strOrNull('topic') ?? '—'} · Cevap: ${q.str('answer').isEmpty ? 'Boş' : q.str('answer')} · Doğru: ${q.strOrNull('correctChoice') ?? '—'}'),
              ]),
              trailing: Text(points(q, 'points', 'maxPoints'), style: mono(context, size: 13)),
            ),
        ])
      else
        TableCard(minWidth: 760, columns: const ['Sınav', '#', 'Konu', 'Metin', 'Cevap', 'Doğru', 'Puan'], rows: [
          for (final q in missed)
            [
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(q.str('examTitle'))),
              Text('${q.strOrNull('label') ?? q.integer('position')}', style: mono(context, size: 13.5)),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 200), child: Text(q.strOrNull('topic') ?? '—')),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: Text(q.strOrNull('text') ?? '—')),
              Text(q.str('answer').isEmpty ? 'Boş' : q.str('answer')),
              Text(q.strOrNull('correctChoice') ?? '—'),
              Text(points(q, 'points', 'maxPoints'), style: mono(context, size: 13.5)),
            ],
        ]),
    ];
  }

  /* ---------- question pool ---------- */

  List<Widget> _poolTab(Json? p, int personId) {
    if (p == null) return [_poolError.isEmpty ? const LoadingView() : Notice(_poolError, tone: Tone.danger)];
    final questions = p.list('questions'), chapters = p.list('attempts_by_chapter'), comments = p.list('comments'), flags = p.list('flags');
    void openQuestion(int qid) => context.push('/courses/$courseId/pool/questions/$qid');
    double? ratio(Json a) => a.integer('attempts') > 0 ? a.integer('correct') / a.integer('attempts') : null;
    return [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => context.push('/courses/$courseId/pool/staff/students/$personId'),
          icon: const Icon(Icons.open_in_new, size: 16),
          label: const Text('Soru havuzundaki öğrenci sayfasını aç'),
        ),
      ),
      Eyebrow('Yazdığı sorular (${questions.length})'),
      if (questions.isEmpty)
        Text('Henüz soru yazmadı.', style: context.text.bodySmall)
      else
        ListCard(children: [
          for (final q in questions)
            RowTile(
              dense: true,
              leading: Text('#${q.integer('id')}', style: mono(context, size: 13, color: context.sis.muted)),
              title: Text(q.str('stem'), maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('Bölüm ${q.integer('chapter_number')} · ${fmtDateTime(q.date('created_at'))}'),
              trailing: Pill(_poolStatus[q.str('status')]?.$1 ?? q.str('status'), tone: _poolStatus[q.str('status')]?.$2 ?? Tone.neutral),
              onTap: () => openQuestion(q.integer('id')),
            ),
        ]),
      const Eyebrow('Bölümlere göre cevapları'),
      if (chapters.isEmpty)
        Text('Henüz soru cevaplamadı.', style: context.text.bodySmall)
      else
        ListCard(children: [
          for (final a in chapters)
            RowTile(
              dense: true,
              title: Text('Bölüm ${a.integer('chapter_number')}'),
              subtitle: Text('${a.integer('attempts')} cevaplanan · ${a.integer('correct')} doğru'),
              trailing: RateBar(ratio(a), width: context.isCompact ? 56 : 120),
            ),
        ]),
      Eyebrow('Yorumları (${comments.length})'),
      if (comments.isEmpty) Text('Yorum yok.', style: context.text.bodySmall),
      for (final cm in comments)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: InkWell(
              onTap: () => openQuestion(cm.integer('question_id')),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${fmtDateTime(cm.date('created_at'))} · #${cm.integer('question_id')} ${cm.str('stem')}', style: context.text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (cm.flag('deleted')) const Pill('Gizlendi', tone: Tone.danger),
                  ]),
                  const SizedBox(height: 4),
                  Text(cm.str('body')),
                ]),
              ),
            ),
          ),
        ),
      Eyebrow('Bildirimleri (${flags.length})'),
      if (flags.isEmpty) Text('Bildirim yok.', style: context.text.bodySmall),
      for (final f in flags)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: InkWell(
              onTap: () => openQuestion(f.integer('question_id')),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${fmtDateTime(f.date('created_at'))} · #${f.integer('question_id')}', style: context.text.bodySmall),
                  const SizedBox(height: 4),
                  Text(f.str('reason')),
                ]),
              ),
            ),
          ),
        ),
    ];
  }
}
