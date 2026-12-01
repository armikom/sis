import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/json.dart';
import '../../core/question_labels.dart';
import '../../ui/html.dart';
import '../../ui/topics.dart';
import '../../ui/widgets.dart';
import 'edit_logic.dart';
import 'exam_api.dart';
import 'exam_widgets.dart';
import 'models.dart';

/// Exam editor (docs/11-EXAMS.md §3.3): title and date, questions of type CHOICE / OPEN / FREE with their option
/// labels, answer key, points, topics, groups of sub-questions with a shared stem, and the content of each question
/// (text, rich HTML, option texts with rationales, explanation). New exam: `/t/exams/new?courseId=…`.
class ExamEditPage extends StatefulWidget {
  const ExamEditPage({super.key, this.examId, this.courseId});
  final int? examId;
  final int? courseId;
  @override
  State<ExamEditPage> createState() => _ExamEditPageState();
}

class _ExamEditPageState extends State<ExamEditPage> {
  Exam? _exam;
  String _courseLabel = '';
  bool _loaded = false;
  bool _busy = false;
  String? _error;
  bool _showProblems = false;

  final _title = TextEditingController();
  String _examDate = '';
  List<QuestionDraft> _rows = [];
  List<GroupDraft> _groups = [];
  final _expanded = <int>{};
  final _topicsOpen = <int>{};

  /// Rows whose "custom labels" box is open (preset "Özel" chosen).
  final _custom = <int>{};
  final _groupOpen = <String>{};

  /// Chapter topics of the course; empty (and the topic picker hidden) when the course has no pool chapters.
  List<Topic> _courseTopics = const [];

  final _bulkCount = TextEditingController(text: '25');
  String _bulkType = 'CHOICE';
  String _bulkLabels = 'ABCD';
  final _bulkPoints = TextEditingController(text: '4');
  final _bulkTopic = TextEditingController();

  final _keyInput = TextEditingController();
  String _keyApplied = '';

  bool get _isEdit => widget.examId != null;
  int? get _courseId => _exam?.courseId ?? widget.courseId;

  @override
  void initState() {
    super.initState();
    _title.addListener(_refresh);
    _keyInput.addListener(_refresh);
    _load();
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _bulkCount.dispose();
    _bulkPoints.dispose();
    _bulkTopic.dispose();
    _keyInput.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (widget.examId != null) {
        final e = await fetchExam(widget.examId!);
        if (!mounted) return;
        _exam = e;
        _title.text = e.title;
        _examDate = e.examDate ?? '';
        _rows = e.sortedQuestions.map(fromDto).toList();
        _groups = groupsFromDto(e.groups);
        _courseLabel = '${e.courseCode} — ${e.courseName}';
      } else if (widget.courseId != null) {
        final c = await fetchCourse(widget.courseId!);
        if (!mounted) return;
        _courseLabel = '${c.str('code')} — ${c.str('name')}';
      } else {
        setState(() => _error = 'Ders belirtilmedi. Sınavı bir ders sayfasından oluşturun.');
        return;
      }
      setState(() {
        _loaded = true;
        _error = null;
      });
      _loadTopics();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  /// Quietly: courses without a pool (404/409) or without chapters just have no topic picker.
  Future<void> _loadTopics() async {
    final cid = _courseId;
    if (cid == null) return;
    try {
      final list = Topic.listFromPool(await fetchCourseTopics(cid));
      if (mounted) setState(() => _courseTopics = list);
    } catch (_) {
      if (mounted) setState(() => _courseTopics = const []);
    }
  }

  /* ---------- rows ---------- */

  void _patch(int key, QuestionDraft Function(QuestionDraft) f) => setState(() => _rows = [for (final r in _rows) r.key == key ? f(r) : r]);

  void _toggle<T>(Set<T> set, T key) => setState(() => set.contains(key) ? set.remove(key) : set.add(key));

  void _setType(int key, String type) => _patch(key, (r) => type == 'CHOICE' ? r.copyWith(type: type) : r.copyWith(type: type, correctChoice: null));

  void _setPoints(int key, String raw) {
    final t = raw.trim().replaceAll(',', '.');
    final v = t.isEmpty ? null : double.tryParse(t);
    _patch(key, (r) => r.copyWith(maxPoints: v != null && v.isFinite ? v : null));
  }

  bool _isPreset(QuestionDraft r) => !_custom.contains(r.key) && labelPresets.any((p) => p.$1 == validLabels(r.labels));

  /// Preset chosen from the list; "Özel" opens the free-text box with the current labels.
  void _setLabelsPreset(int key, String value) {
    if (value == '__custom') {
      setState(() => _custom.add(key));
      return;
    }
    _custom.remove(key);
    _patch(key, (r) => withLabels(r, value));
  }

  QuestionDraft _like(QuestionDraft? src, {String? groupKey}) =>
      src == null ? newRow(groupKey: groupKey) : newRow(type: src.type, labels: src.labels, maxPoints: src.maxPoints, topic: src.topic, groupKey: groupKey);

  void _addRow() {
    if (_rows.length >= maxQuestions) return;
    setState(() => _rows = [..._rows, _like(_rows.isEmpty ? null : _rows.last)]);
  }

  void _addBulk() {
    final room = maxQuestions - _rows.length;
    final count = num.tryParse(_bulkCount.text.trim()) ?? 0;
    final points = double.tryParse(_bulkPoints.text.trim().replaceAll(',', '.')) ?? 0;
    final added = bulkRows(count: count < room ? count : room, type: _bulkType, labels: _bulkLabels, points: points, topic: _bulkTopic.text);
    if (added.isEmpty) return;
    setState(() => _rows = [..._rows, ...added]);
    showToast(context, '${added.length} soru eklendi.');
  }

  void _remove(int key) => setState(() {
        _rows = _rows.where((r) => r.key != key).toList();
        _groups = pruneGroups(_rows, _groups);
      });

  Future<void> _clearRows() async {
    if (!await confirmDialog(context, title: 'Tüm sorular listeden silinsin mi?', confirmLabel: 'Sil', danger: true) || !mounted) return;
    setState(() {
      _rows = [];
      _groups = [];
    });
  }

  void _applyKeyInput() {
    final r = applyKey(_rows, _keyInput.text);
    setState(() {
      _rows = r.rows;
      _keyApplied = '${r.applied} / ${r.choiceTotal} seçenekli soruya cevap anahtarı uygulandı.';
    });
  }

  /* ---------- groups ---------- */

  GroupDraft? _groupOf(String? key) {
    for (final g in _groups) {
      if (g.key == key) return g;
    }
    return null;
  }

  String _groupNumber(List<String> labels, int i) => labels[i].replaceFirst(RegExp(r'[a-zA-Z].*$'), '');

  void _patchGroup(String key, GroupDraft Function(GroupDraft) f) => setState(() => _groups = [for (final g in _groups) g.key == key ? f(g) : g]);

  /// "Grup" field: none, an existing group, or a new group holding only this row.
  void _setGroup(int key, String value) {
    String? groupKey = value.isEmpty ? null : value;
    setState(() {
      if (value == '__new') {
        groupKey = newGroupKey();
        _groups = [..._groups, GroupDraft(key: groupKey!)];
        _groupOpen.add(groupKey!);
      }
      _rows = [for (final r in _rows) r.key == key ? r.copyWith(groupKey: groupKey, subLabel: '') : r];
      _groups = pruneGroups(_rows, _groups);
    });
  }

  /// New group with two sub-questions appended at the end (copying the last row's settings).
  void _addGroup() {
    final groupKey = newGroupKey();
    final last = _rows.isEmpty ? null : _rows.last;
    setState(() {
      _groups = [..._groups, GroupDraft(key: groupKey)];
      _rows = [..._rows, _like(last, groupKey: groupKey), _like(last, groupKey: groupKey)].take(maxQuestions).toList();
      _groupOpen.add(groupKey);
    });
  }

  /// Appends a sub-question right after the group's last row.
  void _addToGroup(String groupKey) {
    if (_rows.length >= maxQuestions) return;
    final last = _rows.lastIndexWhere((r) => r.groupKey == groupKey);
    if (last < 0) return;
    setState(() => _rows = [..._rows.sublist(0, last + 1), _like(_rows[last], groupKey: groupKey), ..._rows.sublist(last + 1)]);
  }

  void _dissolveGroup(String groupKey) => setState(() {
        _rows = [for (final r in _rows) r.groupKey == groupKey ? r.copyWith(groupKey: null, subLabel: '') : r];
        _groups = _groups.where((g) => g.key != groupKey).toList();
      });

  /* ---------- save / delete ---------- */

  Future<void> _save() async {
    setState(() {
      _error = null;
      _showProblems = true;
    });
    if (validate(_title.text, _rows, _groups).isNotEmpty) return;
    final exam = _exam;
    if (exam != null && exam.resultCount > 0) {
      final d = destructiveChanges(exam.questions, _rows);
      if (d.removed + d.typeChanged > 0) {
        final ok = await confirmDialog(context,
            title: 'Girilmiş cevaplar silinecek',
            message: '${d.removed} soru silinecek, ${d.typeChanged} sorunun türü değişecek. Bu sorulara girilmiş cevaplar silinecek. Devam edilsin mi?',
            confirmLabel: 'Devam et',
            danger: true);
        if (!ok || !mounted) return;
      }
    }
    setState(() => _busy = true);
    try {
      // Rich content is sanitized once more on its way out.
      final rows = [for (final r in _rows) r.html.isEmpty ? r : r.copyWith(html: sanitizeHtml(r.html))];
      final groups = [for (final g in _groups) g.html.isEmpty ? g : g.copyWith(html: sanitizeHtml(g.html))];
      final req = buildExamRequest(_title.text, _examDate, rows, groups);
      final saved = await saveExam(examId: exam?.id, courseId: widget.courseId, request: req);
      if (!mounted) return;
      if (exam != null && context.canPop()) {
        context.pop(true); // back to the exam, which reloads
      } else if (exam == null && context.canPop()) {
        context.pushReplacement('/t/exams/${saved.id}');
      } else {
        context.go('/t/exams/${saved.id}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteExam() async {
    final exam = _exam;
    if (exam == null) return;
    final extra = exam.resultCount > 0 ? ' ${exam.resultCount} öğrencinin sonucu da silinecek.' : '';
    final ok = await confirmDialog(context, title: 'Sınav silinsin mi?', message: '"${exam.title}" sınavı silinsin mi?$extra Bu işlem geri alınamaz.', confirmLabel: 'Sınavı sil', danger: true);
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await deleteExam(exam.id);
      if (mounted) context.go('/t/courses/${exam.courseId}');
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = DateTime.tryParse(_examDate) ?? now;
    final d = await showDatePicker(context: context, initialDate: current, firstDate: DateTime(now.year - 10), lastDate: DateTime(now.year + 5));
    if (d == null || !mounted) return;
    setState(() => _examDate = '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
  }

  /* ---------- build ---------- */

  @override
  Widget build(BuildContext context) {
    final pad = context.isCompact ? 12.0 : 24.0;
    final back = _isEdit ? '/t/exams/${widget.examId}' : (_courseId != null ? '/t/courses/$_courseId' : '/t');
    Widget framed(Widget child) => Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1040), child: child));

    final Widget body;
    if (!_loaded) {
      body = _error != null ? ErrorView(message: _error!, onRetry: widget.examId == null && widget.courseId == null ? null : _load) : const LoadingView();
    } else {
      final labels = rowLabels(_rows);
      final starts = groupStarts(_rows);
      final split = splitGroups(_rows).toSet();
      final groupKeys = starts.keys.toList();
      final topicNames = topicsOf(_rows);
      final head = _head(labels);
      final tail = _tail(back);
      body = ListView.builder(
        padding: EdgeInsets.fromLTRB(pad, 8, pad, 48),
        itemCount: _rows.length + 2,
        itemBuilder: (context, n) {
          if (n == 0) return framed(head);
          if (n == _rows.length + 1) return framed(tail);
          final i = n - 1;
          final r = _rows[i];
          final isStart = r.groupKey != null && starts[r.groupKey] == i;
          return framed(Column(key: ValueKey('row-${r.key}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (isStart) _groupHeader(r.groupKey!, _groupNumber(labels, i), split.contains(r.groupKey)),
            _rowCard(r, i, labels, starts, groupKeys, topicNames),
          ]));
        },
      );
    }

    return PageScaffold(
      title: _isEdit ? 'Sınavı düzenle' : 'Yeni sınav',
      subtitle: _courseLabel.isEmpty ? null : _courseLabel,
      backTo: back,
      actions: [
        if (_isEdit && _loaded) IconButton(tooltip: 'Sınavı sil', icon: Icon(Icons.delete_outline, color: context.sis.danger), onPressed: _busy ? null : _deleteExam),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: FilledButton(onPressed: _busy || !_loaded ? null : _save, child: Text(_busy ? 'Kaydediliyor…' : 'Kaydet')),
        ),
      ],
      body: body,
    );
  }

  Widget _head(List<String> labels) {
    final problems = validate(_title.text, _rows, _groups);
    final preview = applyKey(_rows, _keyInput.text);
    final choiceCount = _rows.where((r) => r.type == 'CHOICE').length;
    final answered = _rows.where((r) => r.type == 'CHOICE' && (r.correctChoice ?? '').isNotEmpty).length;
    final current = keyString(_rows);
    final keyBad = preview.letters != preview.choiceTotal || preview.outOfRange.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_error!, tone: Tone.danger)),
      if (problems.isNotEmpty && _showProblems)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: context.sis.dangerSoft, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Lütfen düzeltin:', style: context.text.titleSmall!.copyWith(color: context.sis.danger)),
              const SizedBox(height: 4),
              for (final p in problems.take(30)) Padding(padding: const EdgeInsets.only(top: 2), child: Text('• $p', style: context.text.bodyMedium)),
              if (problems.length > 30) Text('… ve ${problems.length - 30} sorun daha', style: context.text.bodySmall),
            ]),
          ),
        ),
      SectionCard(
        child: AutoGrid(minItemWidth: 240, gap: 12, children: [
          TextField(controller: _title, maxLength: 200, decoration: const InputDecoration(labelText: 'Başlık', hintText: 'Örn. Vize', counterText: '')),
          InkWell(
            onTap: _pickDate,
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'Sınav tarihi',
                suffixIcon: _examDate.isEmpty
                    ? const Icon(Icons.event, size: 20)
                    : IconButton(tooltip: 'Tarihi temizle', icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _examDate = '')),
              ),
              child: Text(_examDate.isEmpty ? '—' : formatExamDate(_examDate)),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Toplu ekle',
        child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
          SizedBox(width: 90, child: TextField(controller: _bulkCount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Adet', isDense: true))),
          SizedBox(
            width: 150,
            child: DropdownButtonFormField<String>(
              initialValue: _bulkType,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tür', isDense: true),
              items: [for (final t in questionTypes) DropdownMenuItem(value: t, child: Text(questionTypeLabels[t]!))],
              onChanged: (v) => setState(() => _bulkType = v ?? 'CHOICE'),
            ),
          ),
          if (_bulkType == 'CHOICE')
            SizedBox(
              width: 130,
              child: DropdownButtonFormField<String>(
                initialValue: _bulkLabels,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Seçenekler', isDense: true),
                items: [for (final (l, name) in labelPresets) DropdownMenuItem(value: l, child: Text(name))],
                onChanged: (v) => setState(() => _bulkLabels = v ?? 'ABCD'),
              ),
            ),
          SizedBox(
            width: 130,
            child: TextField(controller: _bulkPoints, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Soru başı puan', isDense: true)),
          ),
          SizedBox(width: 220, child: TextField(controller: _bulkTopic, maxLength: 120, decoration: const InputDecoration(labelText: 'Konu (isteğe bağlı)', isDense: true, counterText: ''))),
          OutlinedButton(onPressed: _addBulk, child: const Text('Ekle')),
        ]),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Cevap anahtarı',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Seçenek etiketlerini sırayla yazın veya yapıştırın (örn. ABCDA… ya da DYYD, 1011). Boşluk ve noktalama yok sayılır.', style: context.text.bodySmall),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _keyInput,
                autocorrect: false,
                enableSuggestions: false,
                style: mono(context, size: 15),
                decoration: const InputDecoration(hintText: 'ABCDABCD…', isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: preview.letters == 0 || preview.choiceTotal == 0 ? null : _applyKeyInput, child: const Text('Uygula')),
          ]),
          if (_keyInput.text.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                [
                  '${preview.letters} harf girildi, ${preview.choiceTotal} seçenekli soru var.',
                  if (preview.letters < preview.choiceTotal) 'Kalan ${preview.choiceTotal - preview.letters} sorunun anahtarı değişmeyecek.',
                  if (preview.extra > 0) 'Fazla ${preview.extra} harf yok sayılacak.',
                  if (preview.outOfRange.isNotEmpty) 'Seçenek aralığı dışında kalan harf: soru ${preview.outOfRange.map((n) => labels[n - 1]).join(', ')}.',
                ].join(' '),
                style: context.text.bodySmall!.copyWith(color: keyBad ? context.sis.danger : null),
              ),
            ),
          if (_keyApplied.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_keyApplied, style: context.text.bodySmall)),
          const SizedBox(height: 6),
          Text.rich(TextSpan(style: context.text.bodySmall, children: [
            TextSpan(text: 'Mevcut anahtar ($answered/$choiceCount): '),
            TextSpan(text: current.isEmpty ? '—' : current, style: mono(context, size: 13)),
            const TextSpan(text: '  (· = girilmemiş)'),
          ])),
        ]),
      ),
      const SizedBox(height: 16),
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: '${_rows.length}', style: mono(context, weight: FontWeight.w700)),
          const TextSpan(text: ' soru · toplam '),
          TextSpan(text: formatNumber(totalPoints(_rows)), style: mono(context, weight: FontWeight.w700)),
          const TextSpan(text: ' puan'),
        ])),
        OutlinedButton.icon(onPressed: _rows.length >= maxQuestions ? null : _addRow, icon: const Icon(Icons.add, size: 18), label: const Text('Soru ekle')),
        Tooltip(
          message: 'Ortak kökü olan alt sorular (5a, 5b, …)',
          child: OutlinedButton.icon(onPressed: _rows.length >= maxQuestions - 1 ? null : _addGroup, icon: const Icon(Icons.account_tree_outlined, size: 18), label: const Text('Soru grubu ekle')),
        ),
        if (_rows.isNotEmpty) TextButton(onPressed: _clearRows, style: TextButton.styleFrom(foregroundColor: context.sis.danger), child: const Text('Tümünü sil')),
      ]),
      const SizedBox(height: 6),
      Text(
        'Bir sorunun Grup alanından onu bir gruba alabilirsiniz; grup sırayla gelen soruları kapsar ve kağıtta tek numara alır (5a, 5b…). '
        'Seçenekler alanı her sorunun şıklarını belirler: A–D gibi harfler ya da D/Y, T/F, 1/0.',
        style: context.text.bodySmall,
      ),
      const SizedBox(height: 10),
      if (_rows.isEmpty) const EmptyView(message: 'Henüz soru yok. "Toplu ekle" veya "Soru ekle" ile başlayın.', icon: Icons.quiz_outlined),
    ]);
  }

  Widget _tail(String back) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(spacing: 10, runSpacing: 8, children: [
          if (_rows.length > 6) OutlinedButton.icon(onPressed: _rows.length >= maxQuestions ? null : _addRow, icon: const Icon(Icons.add, size: 18), label: const Text('Soru ekle')),
          FilledButton(onPressed: _busy || !_loaded ? null : _save, child: Text(_busy ? 'Kaydediliyor…' : 'Kaydet')),
          OutlinedButton(onPressed: () => context.canPop() ? context.pop() : context.go(back), child: const Text('Vazgeç')),
        ]),
      );

  Widget _groupHeader(String groupKey, String number, bool isSplit) {
    final g = _groupOf(groupKey);
    final open = _groupOpen.contains(groupKey);
    final members = _rows.where((r) => r.groupKey == groupKey).length;
    final c = context.sis;
    return Container(
      margin: const EdgeInsets.only(top: 10, bottom: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.primary)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Soru grubu $number', style: context.text.titleSmall!.copyWith(color: c.primary)),
          Text('· $members alt soru · ortak kök ${open ? 'aşağıda' : 'gizli'}', style: context.text.bodySmall),
          OutlinedButton(onPressed: () => _toggle(_groupOpen, groupKey), child: Text(open ? 'Kökü gizle' : 'Grup kökü (metin / HTML)')),
          OutlinedButton.icon(onPressed: _rows.length >= maxQuestions ? null : () => _addToGroup(groupKey), icon: const Icon(Icons.add, size: 16), label: const Text('Alt soru')),
          Tooltip(
            message: 'Alt sorular bağımsız soru olur; cevaplar silinmez',
            child: TextButton(onPressed: () => _dissolveGroup(groupKey), style: TextButton.styleFrom(foregroundColor: c.danger), child: const Text('Grubu dağıt')),
          ),
        ]),
        if (isSplit)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
              Text('Bu grubun soruları ardışık değil.', style: context.text.bodySmall!.copyWith(color: c.danger)),
              TextButton(onPressed: () => setState(() => _rows = gatherGroup(_rows, groupKey)), child: const Text('Bir araya getir')),
            ]),
          ),
        if (g != null && open) ...[
          const SizedBox(height: 10),
          TextFormField(
            key: ValueKey('gtext-$groupKey'),
            initialValue: g.text,
            minLines: 3,
            maxLines: 10,
            maxLength: maxText,
            autocorrect: false,
            style: TextStyle(fontFamily: 'PlexMono', fontSize: 13, color: c.ink),
            decoration: const InputDecoration(labelText: 'Ortak kök (düz metin)', hintText: 'Alt soruların ortak metni (isteğe bağlı)', alignLabelWithHint: true, counterText: '', filled: true),
            onChanged: (v) => _patchGroup(groupKey, (x) => x.copyWith(text: v)),
          ),
          const SizedBox(height: 10),
          Text('Zengin içerik (HTML; resim, tablo, biçim)', style: context.text.bodySmall),
          const SizedBox(height: 4),
          HtmlEditorField(key: ValueKey('ghtml-$groupKey'), value: g.html, label: 'Grup $number içeriği', onChanged: (v) => _patchGroup(groupKey, (x) => x.copyWith(html: v))),
        ],
      ]),
    );
  }

  Widget _rowCard(QuestionDraft r, int i, List<String> labels, Map<String, int> starts, List<String> groupKeys, List<String> topicNames) {
    final c = context.sis;
    final label = labels[i];
    final choice = r.type == 'CHOICE';
    final content = hasContent(r);
    final letters = lettersOf(r);
    final inherited = inheritedTopics(r);
    final hasTopics = _courseTopics.isNotEmpty;
    final pointsBad = r.maxPoints == null || r.maxPoints! <= 0 || r.maxPoints! > maxPointsLimit;

    InputDecoration dec(String labelText) => InputDecoration(labelText: labelText, isDense: true, counterText: '');

    final fields = Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.start, children: [
      SizedBox(
        width: 132,
        child: DropdownButtonFormField<String>(
          key: ValueKey('type-${r.key}-${r.type}'),
          initialValue: r.type,
          isExpanded: true,
          decoration: dec('Tür'),
          items: [for (final t in questionTypes) DropdownMenuItem(value: t, child: Text(questionTypeLabels[t]!))],
          onChanged: (v) => _setType(r.key, v ?? 'CHOICE'),
        ),
      ),
      SizedBox(
        width: 84,
        child: TextFormField(
          key: ValueKey('pts-${r.key}'),
          initialValue: r.maxPoints == null ? '' : formatPoints(r.maxPoints!),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: mono(context, size: 14),
          decoration: dec('Puan').copyWith(errorText: _showProblems && pointsBad ? '' : null, errorStyle: const TextStyle(height: 0, fontSize: 0)),
          onChanged: (v) => _setPoints(r.key, v),
        ),
      ),
      if (choice) ...[
        SizedBox(
          width: 138,
          child: DropdownButtonFormField<String>(
            key: ValueKey('labels-${r.key}-${_isPreset(r) ? validLabels(r.labels) : '__custom'}'),
            initialValue: _isPreset(r) ? validLabels(r.labels) : '__custom',
            isExpanded: true,
            decoration: dec('Seçenekler'),
            items: [
              for (final (l, name) in labelPresets) DropdownMenuItem(value: l, child: Text(name)),
              DropdownMenuItem(value: '__custom', child: Text('Özel: ${_isPreset(r) ? '…' : describeLabels(normalizeLabels(r.labels) ?? r.labels)}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => _setLabelsPreset(r.key, v ?? 'ABCD'),
          ),
        ),
        if (_custom.contains(r.key))
          SizedBox(
            width: 150,
            child: TextFormField(
              key: ValueKey('custom-${r.key}'),
              initialValue: r.labels,
              autocorrect: false,
              style: mono(context, size: 14),
              decoration: dec('Özel etiketler').copyWith(hintText: 'örn. DY, 10, ABCDEFGH', errorText: labelsOk(r.labels) ? null : 'Geçersiz'),
              onChanged: (v) => _patch(r.key, (x) => withLabels(x, v)),
            ),
          ),
        SizedBox(
          width: 96,
          child: DropdownButtonFormField<String>(
            key: ValueKey('key-${r.key}-${r.correctChoice}-${letters.join()}'),
            initialValue: letters.contains(r.correctChoice) ? r.correctChoice : '',
            isExpanded: true,
            decoration: dec('Doğru'),
            items: [
              const DropdownMenuItem(value: '', child: Text('—')),
              for (final l in letters) DropdownMenuItem(value: l, child: Text(l, style: mono(context, size: 14))),
            ],
            onChanged: (v) => _patch(r.key, (x) => x.copyWith(correctChoice: (v ?? '').isEmpty ? null : v)),
          ),
        ),
      ],
      SizedBox(
        width: 128,
        child: DropdownButtonFormField<String>(
          key: ValueKey('group-${r.key}-${r.groupKey}-${groupKeys.join(',')}'),
          initialValue: r.groupKey != null && groupKeys.contains(r.groupKey) ? r.groupKey : '',
          isExpanded: true,
          decoration: dec('Grup'),
          items: [
            const DropdownMenuItem(value: '', child: Text('—')),
            for (final gk in groupKeys) DropdownMenuItem(value: gk, child: Text('Grup ${_groupNumber(labels, starts[gk]!)}')),
            const DropdownMenuItem(value: '__new', child: Text('+ Yeni grup')),
          ],
          onChanged: (v) => _setGroup(r.key, v ?? ''),
        ),
      ),
      if (r.groupKey != null)
        SizedBox(
          width: 76,
          child: Tooltip(
            message: 'Alt soru etiketi (boş = sırayla a, b, c…)',
            child: TextFormField(
              key: ValueKey('sub-${r.key}-${r.groupKey}'),
              initialValue: r.subLabel,
              maxLength: maxSubLabel,
              textAlign: TextAlign.center,
              decoration: dec('Alt').copyWith(hintText: 'a'),
              onChanged: (v) => _patch(r.key, (x) => x.copyWith(subLabel: v)),
            ),
          ),
        ),
      SizedBox(
        width: 220,
        child: _TopicNameField(key: ValueKey('topic-${r.key}'), initial: r.topic, suggestions: topicNames, decoration: dec('Konu'), onChanged: (v) => _patch(r.key, (x) => x.copyWith(topic: v))),
      ),
    ]);

    final actions = Wrap(spacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (hasTopics)
        TextButton.icon(
          onPressed: () => _toggle(_topicsOpen, r.key),
          icon: Icon(_topicsOpen.contains(r.key) ? Icons.bookmark : Icons.bookmark_outline, size: 16),
          label: Text('${r.topicIds.length + inherited.length} konu'),
        ),
      TextButton.icon(
        onPressed: () {
          // Opening the content editor marks the row so its options/explanation are sent on save.
          if (!_expanded.contains(r.key)) _patch(r.key, (x) => x.copyWith(contentEdited: true));
          _toggle(_expanded, r.key);
        },
        icon: Icon(content ? Icons.edit_note : Icons.notes, size: 18),
        label: Text(_expanded.contains(r.key) ? 'İçeriği gizle' : (content ? 'İçerik (kayıtlı)' : 'İçerik')),
        style: content ? null : TextButton.styleFrom(foregroundColor: c.muted),
      ),
      IconButton(tooltip: 'Yukarı taşı', visualDensity: VisualDensity.compact, icon: const Icon(Icons.arrow_upward, size: 18), onPressed: i == 0 ? null : () => setState(() => _rows = moveRow(_rows, i, -1))),
      IconButton(
          tooltip: 'Aşağı taşı',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.arrow_downward, size: 18),
          onPressed: i == _rows.length - 1 ? null : () => setState(() => _rows = moveRow(_rows, i, 1))),
      IconButton(tooltip: 'Soruyu sil', visualDensity: VisualDensity.compact, icon: Icon(Icons.close, size: 18, color: c.danger), onPressed: () => _remove(r.key)),
    ]);

    return Card(
      margin: EdgeInsets.only(left: r.groupKey != null ? 14 : 0, bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 44, child: Padding(padding: const EdgeInsets.only(top: 10), child: Text(label, style: mono(context, size: 16, weight: FontWeight.w700, color: r.groupKey != null ? c.primary : null)))),
            Expanded(child: fields),
          ]),
          Align(alignment: Alignment.centerRight, child: actions),
          if (hasTopics && _topicsOpen.contains(r.key))
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 4, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (inherited.isNotEmpty) ...[
                  Text('Havuz sorusundan gelen konular:', style: context.text.bodySmall),
                  const SizedBox(height: 4),
                  TopicChips(inherited),
                  const SizedBox(height: 8),
                ],
                TopicPicker(topics: _courseTopics, selected: r.topicIds, onChanged: (ids) => _patch(r.key, (x) => x.copyWith(topicIds: ids))),
              ]),
            ),
          if (_expanded.contains(r.key)) Padding(padding: const EdgeInsets.fromLTRB(0, 4, 4, 8), child: _contentEditor(r, label)),
        ]),
      ),
    );
  }

  Widget _contentEditor(QuestionDraft r, String label) {
    final c = context.sis;
    final monoText = TextStyle(fontFamily: 'PlexMono', fontSize: 13, color: c.ink);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Soru $label içeriği', style: context.text.titleSmall),
      const SizedBox(height: 8),
      TextFormField(
        key: ValueKey('text-${r.key}'),
        initialValue: r.text,
        minLines: 4,
        maxLines: 14,
        maxLength: maxText,
        autocorrect: false,
        style: monoText,
        decoration: const InputDecoration(
            labelText: 'Soru metni (düz metin)', hintText: 'Soru metni (isteğe bağlı; kod blokları olduğu gibi saklanır)', alignLabelWithHint: true, counterText: ''),
        onChanged: (v) => _patch(r.key, (x) => x.copyWith(text: v)),
      ),
      const SizedBox(height: 10),
      Text('Zengin içerik (HTML; resim, tablo, biçim) — varsa öğrenciye düz metin yerine bu gösterilir', style: context.text.bodySmall),
      const SizedBox(height: 4),
      HtmlEditorField(
        key: ValueKey('html-${r.key}'),
        value: r.html,
        label: 'Soru $label HTML içeriği',
        onChanged: (v) => _patch(r.key, (x) => x.copyWith(html: v, contentEdited: true)),
      ),
      if (r.type == 'CHOICE') ...[
        const SizedBox(height: 10),
        for (final o in optionRows(r))
          Container(
            key: ValueKey('opt-${r.key}-${o.letter}'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: r.correctChoice == o.letter ? c.successSoft : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: r.correctChoice == o.letter ? c.success : c.line),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 56,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.letter, style: mono(context, size: 16, weight: FontWeight.w700)),
                  if (r.correctChoice == o.letter) const FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Pill('doğru', tone: Tone.success)),
                ]),
              ),
              Expanded(
                child: Column(children: [
                  TextFormField(
                    key: ValueKey('otext-${r.key}-${o.letter}'),
                    initialValue: o.text,
                    minLines: 1,
                    maxLines: 6,
                    maxLength: maxOptionText,
                    style: monoText,
                    decoration: InputDecoration(hintText: '${o.letter} seçeneğinin metni', isDense: true, counterText: ''),
                    onChanged: (v) => _patch(r.key, (x) => x.copyWith(options: setOption(x.options, o.letter, text: v), contentEdited: true)),
                  ),
                  const SizedBox(height: 4),
                  TextFormField(
                    key: ValueKey('owhy-${r.key}-${o.letter}'),
                    initialValue: o.rationale,
                    minLines: 1,
                    maxLines: 6,
                    maxLength: maxRationale,
                    decoration: const InputDecoration(hintText: 'Açıklama (neden doğru/yanlış)', isDense: true, counterText: ''),
                    onChanged: (v) => _patch(r.key, (x) => x.copyWith(options: setOption(x.options, o.letter, rationale: v), contentEdited: true)),
                  ),
                ]),
              ),
            ]),
          ),
      ],
      const SizedBox(height: 6),
      TextFormField(
        key: ValueKey('expl-${r.key}'),
        initialValue: r.explanation,
        minLines: 3,
        maxLines: 10,
        maxLength: maxExplanation,
        decoration: const InputDecoration(labelText: 'Cevap açıklaması', hintText: 'Doğru cevabın genel açıklaması (isteğe bağlı)', alignLabelWithHint: true, counterText: ''),
        onChanged: (v) => _patch(r.key, (x) => x.copyWith(explanation: v)),
      ),
    ]);
  }
}

/// Free-text topic of a question with the topics already used in this exam as suggestions.
class _TopicNameField extends StatelessWidget {
  const _TopicNameField({super.key, required this.initial, required this.suggestions, required this.decoration, required this.onChanged});
  final String initial;
  final List<String> suggestions;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Autocomplete<String>(
        initialValue: TextEditingValue(text: initial),
        optionsBuilder: (v) {
          final q = trLower(v.text.trim());
          if (q.isEmpty) return const Iterable<String>.empty();
          return suggestions.where((s) => s != v.text.trim() && trLower(s).contains(q)).take(8);
        },
        onSelected: onChanged,
        fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
          controller: controller,
          focusNode: focusNode,
          maxLength: 120,
          decoration: decoration,
          onChanged: onChanged,
          onSubmitted: (_) => onSubmit(),
        ),
      );
}
