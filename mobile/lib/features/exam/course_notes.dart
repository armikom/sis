import 'package:material_ui/material_ui.dart';

import '../../ui/widgets.dart';
import 'exam_api.dart';
import 'memory_logic.dart';

/// What a note can be tied to: topic labels, students (number, name) and exams (id, title) of the course.
class NoteOptions {
  const NoteOptions({this.topics = const [], this.students = const [], this.exams = const []});
  final List<String> topics;
  final List<(String, String)> students;
  final List<(int, String)> exams;
}

/// Opens the note form (new note when [note] is null; [initial] pre-fills a new one). Returns the saved note.
Future<CourseNote?> showNoteForm(BuildContext context, {required int courseId, CourseNote? note, NoteRequest? initial, required NoteOptions options}) =>
    showAdaptiveSheet<CourseNote>(
      context,
      title: note == null ? 'Yeni not' : 'Notu düzenle',
      maxWidth: 620,
      builder: (_) => _NoteForm(courseId: courseId, note: note, initial: initial, options: options),
    );

/// Asks, then deletes the note; true when it was deleted.
Future<bool> confirmDeleteNote(BuildContext context, CourseNote note) async {
  final ok = await confirmDialog(context, title: 'Not silinsin mi?', message: 'Bu not kalıcı olarak silinecek.', confirmLabel: 'Sil', danger: true);
  if (!ok || !context.mounted) return false;
  final done = await guard(context, () async {
    await deleteCourseNote(note.id);
    return true;
  }, success: 'Not silindi.');
  return done ?? false;
}

class _NoteForm extends StatefulWidget {
  const _NoteForm({required this.courseId, this.note, this.initial, required this.options});
  final int courseId;
  final CourseNote? note;
  final NoteRequest? initial;
  final NoteOptions options;
  @override
  State<_NoteForm> createState() => _NoteFormState();
}

class _NoteFormState extends State<_NoteForm> {
  late final TextEditingController _body;
  late String _topic, _student, _exam;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final n = widget.note;
    final i = widget.initial;
    _body = TextEditingController(text: n?.body ?? i?.body ?? '');
    _topic = n?.topic ?? i?.topic ?? '';
    _student = n?.studentNo ?? i?.studentNo ?? '';
    _exam = '${n?.examId ?? i?.examId ?? ''}';
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final body = _body.text.trim();
    if (body.isEmpty) {
      setState(() => _error = 'Not metni boş olamaz.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final req = NoteRequest(body: body, topic: _topic, studentNo: _student, examId: int.tryParse(_exam));
    try {
      final saved = widget.note == null ? await createCourseNote(widget.courseId, req) : await updateCourseNote(widget.note!.id, req);
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.options;
    final n = widget.note;
    final topics = withCurrent(o.topics, _topic.isEmpty ? null : _topic);
    final students = withCurrent<(String, String)>(o.students, _student.isEmpty ? null : (_student, n?.studentNo == _student ? n?.fullName ?? '' : ''), (a, b) => a.$1 == b.$1);
    final examId = int.tryParse(_exam);
    final exams = withCurrent<(int, String)>(o.exams, examId == null ? null : (examId, n?.examId == examId ? n?.examTitle ?? 'Sınav #$examId' : 'Sınav #$examId'), (a, b) => a.$1 == b.$1);
    InputDecoration dec(String label) => InputDecoration(labelText: label, isDense: true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Ders hafızası: yalnızca dersin hocaları ve asistanları görür. İsterseniz notu bir konuya, öğrenciye veya sınava bağlayın.', style: context.text.bodySmall),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('note-body'),
        controller: _body,
        minLines: 3,
        maxLines: 8,
        maxLength: 5000,
        autofocus: n == null && (widget.initial?.body ?? '').isEmpty,
        decoration: const InputDecoration(labelText: 'Not', hintText: 'Örn. Bu konu bir sonraki derste tekrar edilecek.', alignLabelWithHint: true),
      ),
      const SizedBox(height: 6),
      DropdownButtonFormField<String>(
        key: ValueKey('note-topic-$_topic'),
        initialValue: _topic,
        isExpanded: true,
        decoration: dec('Konu (isteğe bağlı)'),
        items: [
          const DropdownMenuItem(value: '', child: Text('—')),
          for (final t in topics) DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => _topic = v ?? ''),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('note-student-$_student'),
        initialValue: _student,
        isExpanded: true,
        decoration: dec('Öğrenci (isteğe bağlı)'),
        items: [
          const DropdownMenuItem(value: '', child: Text('—')),
          for (final (no, name) in students)
            DropdownMenuItem(
              value: no,
              child: Text.rich(TextSpan(children: [TextSpan(text: no, style: mono(context, size: 13)), if (name.isNotEmpty) TextSpan(text: '  $name')]), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => _student = v ?? ''),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('note-exam-$_exam'),
        initialValue: _exam,
        isExpanded: true,
        decoration: dec('Sınav (isteğe bağlı)'),
        items: [
          const DropdownMenuItem(value: '', child: Text('—')),
          for (final (id, title) in exams) DropdownMenuItem(value: '$id', child: Text(title, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => _exam = v ?? ''),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_error!, tone: Tone.danger)),
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        const SizedBox(width: 8),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Kaydediliyor…' : 'Kaydet')),
      ]),
    ]);
  }
}

/// The notes of a course (or of one student) as a list: body, the topic/student/exam it is tied to, author and date,
/// edit and delete. Long lists show the newest [limit] until "show all".
class NotesList extends StatefulWidget {
  const NotesList({
    super.key,
    required this.notes,
    required this.onEdit,
    required this.onDelete,
    this.onStudent,
    this.onExam,
    this.showStudent = true,
    this.emptyText = 'Henüz not yok.',
    this.limit = 5,
  });
  final List<CourseNote> notes;
  final void Function(CourseNote) onEdit;
  final void Function(CourseNote) onDelete;
  final void Function(String studentNo)? onStudent;
  final void Function(int examId)? onExam;
  final bool showStudent;
  final String emptyText;
  final int limit;
  @override
  State<NotesList> createState() => _NotesListState();
}

class _NotesListState extends State<NotesList> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final notes = widget.notes;
    if (notes.isEmpty) return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(widget.emptyText, style: context.text.bodySmall));
    final shown = _all || notes.length <= widget.limit ? notes : notes.take(widget.limit).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListCard(children: [for (final n in shown) _tile(n)]),
      if (shown.length < notes.length)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(() => _all = true), child: Text('Tümünü göster (${notes.length})')),
        ),
    ]);
  }

  Widget _chip(String label, IconData icon, Tone tone, VoidCallback? onTap) {
    final pill = Pill(label, tone: tone, icon: icon);
    return onTap == null ? pill : InkWell(borderRadius: BorderRadius.circular(6), onTap: onTap, child: pill);
  }

  Widget _tile(CourseNote n) {
    final meta = [
      if ((n.authorName ?? '').isNotEmpty) n.authorName!,
      fmtDateTime(n.createdAt),
      if (n.edited) 'düzenlendi',
    ].join(' · ');
    final chips = [
      if (n.topic != null) _chip(n.topic!, Icons.label_outline, Tone.info, null),
      if (widget.showStudent && n.studentNo != null)
        _chip(noteStudentLabel(n), Icons.person_outline, Tone.purple, widget.onStudent == null ? null : () => widget.onStudent!(n.studentNo!)),
      if (n.examId != null) _chip(n.examTitle ?? 'Sınav #${n.examId}', Icons.quiz_outlined, Tone.neutral, widget.onExam == null ? null : () => widget.onExam!(n.examId!)),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (chips.isNotEmpty) ...[Wrap(spacing: 6, runSpacing: 4, children: chips), const SizedBox(height: 6)],
            SelectableText(n.body, style: context.text.bodyMedium),
            const SizedBox(height: 4),
            Text(meta, style: context.text.bodySmall),
          ]),
        ),
        IconButton(tooltip: 'Notu düzenle', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => widget.onEdit(n)),
        IconButton(tooltip: 'Notu sil', icon: Icon(Icons.delete_outline, size: 18, color: context.sis.danger), onPressed: () => widget.onDelete(n)),
      ]),
    );
  }
}
