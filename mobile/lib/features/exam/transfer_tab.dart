import 'package:material_ui/material_ui.dart';

import '../../ui/widgets.dart';
import 'exam_api.dart';
import 'exam_widgets.dart';
import 'memory_logic.dart';
import 'detail_logic.dart';
import 'models.dart' show Exam, ExamQuestion;

/// "Transfer analizi" of an exam: pair each question with its isomorphic version on an earlier exam of the course
/// (plus the distractor that repeats the earlier answer), then compare the same students' success on both.
class TransferTab extends StatefulWidget {
  const TransferTab({super.key, required this.exam, required this.data, required this.onData, required this.onAddNote});
  final Exam exam;
  final TransferData data;

  /// The server's answer after the pairs were saved.
  final void Function(TransferData) onData;

  /// Opens the note form with the summary of [TransferData].
  final void Function(TransferData) onAddNote;

  @override
  State<TransferTab> createState() => _TransferTabState();
}

class _TransferTabState extends State<TransferTab> {
  late Map<int, PairChoice> _draft;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _draft = pairsOf(widget.data);
  }

  @override
  void didUpdateWidget(TransferTab old) {
    super.didUpdateWidget(old);
    if (!identical(old.data, widget.data)) _draft = pairsOf(widget.data);
  }

  List<ExamQuestion> get _questions => widget.exam.sortedQuestions;

  List<PairEdit> get _changes => changedPairs(pairsOf(widget.data), _draft, [for (final q in _questions) q.id]);

  Future<void> _save() async {
    final changes = _changes;
    if (changes.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final t = await saveExamPairs(widget.exam.id, changes);
      if (!mounted) return;
      widget.onData(t);
      showToast(context, 'Soru eşleri kaydedildi.');
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.data;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        'Bu sınavın sorularını dersin önceki sınavlarındaki eş yapılı (aynı kavramı farklı biçimde soran) sorularla eşleştirin. '
        'Aynı öğrencilerin iki sorudaki başarısı karşılaştırılır; önceki sorunun cevabını tekrar eden yanlış seçenek "tanıma çeldiricisi" olarak işaretlenebilir.',
        style: context.text.bodySmall,
      ),
      const SizedBox(height: 12),
      if (t.pairedQuestions > 0) ..._results(t) else const Notice('Henüz eşleştirilmiş soru yok. Aşağıdan soruları önceki sınavların sorularıyla eşleştirin.'),
      const Eyebrow('Soru eşleri'),
      _editor(t),
    ]);
  }

  /* ---------- results ---------- */

  List<Widget> _results(TransferData t) {
    final tone = switch (t.band) { 'TRANSFER' => Tone.success, 'PARTIAL' => Tone.warning, 'RECOGNITION' => Tone.danger, _ => Tone.neutral };
    final picks = t.recognitionPicks == null || t.recognitionOpportunities == null ? '' : '${t.recognitionPicks} / ${t.recognitionOpportunities} fırsat';
    final paired = pairedQuestions(t);
    final students = sortTransferStudents(t.students);
    final th = t.thresholds;
    return [
      AutoGrid(minItemWidth: 160, children: [
        _Stat(label: 'Bu sınav ortalaması', value: formatPercent(t.average), note: '${t.participants} katılımcı'),
        _Stat(label: 'Önceki sınav (aynı öğrenciler)', value: formatPercent(t.earlierAverage), note: 'eş soruların sınavları'),
        _Stat(label: 'Tanıma çeldiricisi oranı', value: formatPercent1(t.recognitionShare), note: picks.isEmpty ? 'tanıma seçeneği tanımlı değil' : picks),
        _Stat(label: 'Tanıma seçen öğrenci', value: '${t.studentsWithRecognition}', note: '${t.pairedQuestions} eşleştirilmiş soru'),
      ]),
      const SizedBox(height: 12),
      if (t.band != null)
        Notice('${bandLabel(t.band)} (${t.band}): ${bandText(t.band)}', tone: tone, icon: Icons.insights_outlined)
      else
        const Notice('Bant hesaplanamadı: eşleştirilmiş sorularda henüz sonuç yok.', tone: Tone.warning),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(onPressed: () => widget.onAddNote(t), icon: const Icon(Icons.bookmark_add_outlined, size: 18), label: const Text('Ders hafızasına not ekle')),
      ),
      const Eyebrow('Eşleştirilmiş sorular'),
      Text('Yüzdeler, iki soruyu da cevaplayan aynı öğrencilere göre. Düşüş puan farkıdır (önceki − bu sınav); '
          '${formatNumber((th.drop * 100).round())} puanı aşan düşüş ve %${formatNumber((th.recognition * 100).round())} üstü tanıma çeldiricisi oranı vurgulanır.',
          style: context.text.bodySmall),
      const SizedBox(height: 8),
      ListCard(children: [
        if (!context.isCompact)
          _Cells(header: true, cells: const [
            (Text('Soru'), 56.0, 0, false),
            (Text('Konu'), null, 2, false),
            (Text('Eşi'), null, 3, false),
            (Text('Önceki'), 70.0, 0, true),
            (Text('Bu sınav'), 70.0, 0, true),
            (Text('Düşüş'), 80.0, 0, true),
            (Text('Tanıma çeldiricisi'), null, 2, true),
          ]),
        for (final q in paired) _questionRow(q),
      ]),
      const Eyebrow('Öğrenciler'),
      Text('İşaretli: önceki sınavda en az ${formatPercent(th.studentHigh)} iken bu sınavda ${formatPercent(th.studentLow)} altı, '
          'ya da en az ${th.studentRecognition} tanıma çeldiricisi seçimi.',
          style: context.text.bodySmall),
      const SizedBox(height: 8),
      if (students.isEmpty)
        const EmptyView(message: 'Karşılaştırılacak öğrenci yok.', icon: Icons.people_outline)
      else
        ListCard(children: [
          if (!context.isCompact)
            _Cells(header: true, cells: const [
              (Text('No'), 110.0, 0, false),
              (Text('Ad Soyad'), null, 3, false),
              (Text('Bu sınav'), 70.0, 0, true),
              (Text('Önceki'), 70.0, 0, true),
              (Text('Düşüş'), 70.0, 0, true),
              (Text('Tanıma seçimleri'), null, 2, true),
            ]),
          for (final s in students) _studentRow(s),
        ]),
    ];
  }

  Widget _dropText(num? drop, bool flag) => flag
      ? Pill(formatDropPoints(drop), tone: Tone.danger, icon: Icons.trending_down)
      : Text(formatDropPoints(drop), style: mono(context, size: 13));

  Widget _recognitionText(TransferQuestion q) {
    if (q.recognitionChoice == null) return Text('—', style: context.text.bodySmall);
    final label = '${q.recognitionChoice} · ${formatPercent1(q.recognitionShare)}${q.recognitionCount == null ? '' : ' (${q.recognitionCount})'}';
    return q.recognitionFlag ? Pill(label, tone: Tone.warning, icon: Icons.visibility_outlined) : Text(label, style: mono(context, size: 13));
  }

  Widget _questionRow(TransferQuestion q) {
    final pair = '${q.pairedExamTitle ?? '—'} · Soru ${q.pairedLabel ?? '?'}';
    Widget rate(num? v) => Text(formatPercent(v), style: mono(context, size: 13, color: levelColor(context, rateLevel(v))));
    final bg = q.dropFlag || q.recognitionFlag ? context.sis.warningSoft.withValues(alpha: 0.5) : null;
    if (context.isCompact) {
      return Container(
        color: bg,
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '${q.printed}. ', style: mono(context, weight: FontWeight.w700)),
            if (q.topic != null) TextSpan(text: q.topic, style: context.text.bodyMedium),
          ])),
          Text('Eşi: $pair', style: context.text.bodySmall),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text.rich(TextSpan(children: [TextSpan(text: 'Önceki ', style: context.text.bodySmall), TextSpan(text: formatPercent(q.pairedRate), style: mono(context, size: 13))])),
            Text.rich(TextSpan(children: [TextSpan(text: 'Bu sınav ', style: context.text.bodySmall), TextSpan(text: formatPercent(q.rateSameStudents), style: mono(context, size: 13))])),
            Row(mainAxisSize: MainAxisSize.min, children: [Text('Düşüş ', style: context.text.bodySmall), _dropText(q.drop, q.dropFlag)]),
            if (q.recognitionChoice != null) Row(mainAxisSize: MainAxisSize.min, children: [Text('Tanıma ', style: context.text.bodySmall), _recognitionText(q)]),
          ]),
          Text('${q.sameStudents} ortak öğrenci', style: context.text.bodySmall),
        ]),
      );
    }
    return Container(
      color: bg,
      child: _Cells(cells: [
        (Text('${q.printed}.', style: mono(context, weight: FontWeight.w700)), 56.0, 0, false),
        (Text(q.topic ?? '—', overflow: TextOverflow.ellipsis, style: context.text.bodyMedium), null, 2, false),
        (Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(pair, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
          Text('${q.sameStudents} ortak öğrenci', style: context.text.bodySmall),
        ]), null, 3, false),
        (rate(q.pairedRate), 70.0, 0, true),
        (rate(q.rateSameStudents), 70.0, 0, true),
        (_dropText(q.drop, q.dropFlag), 80.0, 0, true),
        (_recognitionText(q), null, 2, true),
      ]),
    );
  }

  Widget _studentRow(TransferStudent s) {
    final choices = s.recognitionChoices.isEmpty
        ? Text('—', style: context.text.bodySmall)
        : Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.end, children: [for (final c in s.recognitionChoices) TextPill(c, tone: Tone.warning)]);
    final bg = s.flagged ? context.sis.dangerSoft : null;
    final name = Text.rich(TextSpan(children: [
      TextSpan(text: s.fullName.isEmpty ? '—' : s.fullName, style: context.text.bodyMedium!.copyWith(fontWeight: s.flagged ? FontWeight.w600 : null)),
    ]), overflow: TextOverflow.ellipsis);
    final flag = s.flagged ? Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.flag_outlined, size: 16, color: context.sis.danger, semanticLabel: 'İşaretli')) : null;
    if (context.isCompact) {
      return Container(
        color: bg,
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(s.studentNo, style: mono(context, size: 13)),
            const SizedBox(width: 8),
            Expanded(child: name),
            ?flag,
          ]),
          const SizedBox(height: 4),
          Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text.rich(TextSpan(children: [TextSpan(text: 'Bu sınav ', style: context.text.bodySmall), TextSpan(text: formatPercent(s.percent), style: mono(context, size: 13))])),
            Text.rich(TextSpan(children: [TextSpan(text: 'Önceki ', style: context.text.bodySmall), TextSpan(text: formatPercent(s.earlierPercent), style: mono(context, size: 13))])),
            Text.rich(TextSpan(children: [TextSpan(text: 'Düşüş ', style: context.text.bodySmall), TextSpan(text: formatDropPoints(s.drop), style: mono(context, size: 13))])),
          ]),
          if (s.recognitionChoices.isNotEmpty) ...[const SizedBox(height: 4), Align(alignment: Alignment.centerLeft, child: choices)],
        ]),
      );
    }
    return Container(
      color: bg,
      child: _Cells(cells: [
        (Text(s.studentNo, style: mono(context, size: 13)), 110.0, 0, false),
        (Row(children: [Flexible(child: name), ?flag]), null, 3, false),
        (Text(formatPercent(s.percent), style: mono(context, size: 13, color: levelColor(context, rateLevel(s.percent)))), 70.0, 0, true),
        (Text(formatPercent(s.earlierPercent), style: mono(context, size: 13)), 70.0, 0, true),
        (Text(formatDropPoints(s.drop), style: mono(context, size: 13)), 70.0, 0, true),
        (choices, null, 2, true),
      ]),
    );
  }

  /* ---------- pair editor ---------- */

  Widget _editor(TransferData t) {
    final qs = _questions;
    if (qs.isEmpty) return const EmptyView(message: 'Bu sınavda soru yok.');
    if (t.candidates.isEmpty) {
      return const Notice('Bu dersin eşleştirilebilecek başka sınavı yok. Önceki bir sınav oluşturulduğunda sorular onunla eşleştirilebilir.', tone: Tone.warning);
    }
    final byId = {for (final q in t.questions) q.questionId: q};
    final changes = _changes.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListCard(children: [for (final q in qs) _pairRow(q, byId[q.id], t.candidates)]),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(_error!, tone: Tone.danger)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (changes > 0) Text('$changes soruda kaydedilmemiş değişiklik', style: context.text.bodySmall),
        TextButton(onPressed: changes == 0 || _saving ? null : () => setState(() => _draft = pairsOf(widget.data)), child: const Text('Geri al')),
        FilledButton.icon(
          onPressed: changes == 0 || _saving ? null : _save,
          icon: const Icon(Icons.save_outlined, size: 18),
          label: Text(_saving ? 'Kaydediliyor…' : 'Eşleri kaydet'),
        ),
      ]),
    ]);
  }

  Widget _pairRow(ExamQuestion q, TransferQuestion? tq, List<CandidateExam> candidates) {
    final choice = _draft[q.id] ?? (paired: null, recognition: null);
    final found = findCandidate(candidates, choice.paired);
    // Header rows of the exams are disabled entries with negative values; 0 is "no pair".
    final items = <DropdownMenuItem<int>>[const DropdownMenuItem(value: 0, child: Text('— Eşi yok'))];
    final selected = <Widget>[const Text('— Eşi yok')];
    var header = 0;
    for (final e in candidates) {
      header--;
      items.add(DropdownMenuItem(
        value: header,
        enabled: false,
        child: Text('${e.title} · ${formatExamDate(e.examDate)}', style: context.text.labelMedium!.copyWith(color: context.sis.muted), overflow: TextOverflow.ellipsis),
      ));
      selected.add(Text(e.title, overflow: TextOverflow.ellipsis));
      for (final cq in e.questions) {
        final detail = cq.topic ?? cq.text ?? '';
        items.add(DropdownMenuItem(
          value: cq.id,
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: 'Soru ${cq.label ?? '#${cq.id}'}', style: mono(context, size: 13, weight: FontWeight.w600)),
                if (cq.correctChoice != null) TextSpan(text: ' (${cq.correctChoice})', style: mono(context, size: 12, color: context.sis.success)),
                if (detail.isNotEmpty) TextSpan(text: '  $detail', style: context.text.bodySmall),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ));
        selected.add(Text(candidateLabel(e, cq), overflow: TextOverflow.ellipsis));
      }
    }
    // A pair the server knows but the candidate list does not (should not happen): keep it selectable.
    if (choice.paired != null && found == null) {
      final label = '${tq?.pairedExamTitle ?? 'Sınav'} · Soru ${tq?.pairedLabel ?? '#${choice.paired}'}';
      items.add(DropdownMenuItem(value: choice.paired!, child: Text(label, overflow: TextOverflow.ellipsis)));
      selected.add(Text(label, overflow: TextOverflow.ellipsis));
    }
    final wrong = wrongLetters(q.letters, q.correctChoice);
    final recognition = choice.paired == null || !wrong.contains(choice.recognition) ? '' : choice.recognition!;

    final pairField = DropdownButtonFormField<int>(
      key: ValueKey('pair-${q.id}-${choice.paired}'),
      initialValue: choice.paired ?? 0,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Eş soru (önceki sınav)', isDense: true),
      items: items,
      selectedItemBuilder: (_) => selected,
      onChanged: (v) => setState(() => _draft = {..._draft, q.id: (paired: v == null || v <= 0 ? null : v, recognition: v == null || v <= 0 ? null : choice.recognition)}),
    );
    final recField = DropdownButtonFormField<String>(
      key: ValueKey('rec-${q.id}-${choice.paired}-$recognition'),
      initialValue: recognition,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Tanıma çeldiricisi', isDense: true),
      items: [
        const DropdownMenuItem(value: '', child: Text('Yok')),
        for (final l in wrong) DropdownMenuItem(value: l, child: Text(l, style: mono(context, size: 14))),
      ],
      onChanged: choice.paired == null || wrong.isEmpty ? null : (v) => setState(() => _draft = {..._draft, q.id: (paired: choice.paired, recognition: (v ?? '').isEmpty ? null : v)}),
    );
    final head = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(TextSpan(children: [
        TextSpan(text: '${q.printed}. ', style: mono(context, weight: FontWeight.w700)),
        if ((q.topic ?? '').isNotEmpty) TextSpan(text: q.topic, style: context.text.bodyMedium),
      ])),
      if ((q.correctChoice ?? '').isNotEmpty) Text('Anahtar: ${q.correctChoice}', style: mono(context, size: 12, color: context.sis.success)),
    ]);
    final preview = found?.$2.text;
    final hint = preview == null
        ? null
        : Text('Eşin metni: $preview${found!.$2.correctChoice == null ? '' : ' · doğru: ${found.$2.correctChoice}'}',
            maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: context.isCompact
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              head,
              const SizedBox(height: 8),
              pairField,
              if (hint != null) Padding(padding: const EdgeInsets.only(top: 4), child: hint),
              if (wrong.isNotEmpty) ...[const SizedBox(height: 10), recField],
            ])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 180, child: head),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  pairField,
                  if (hint != null) Padding(padding: const EdgeInsets.only(top: 4), child: hint),
                ]),
              ),
              const SizedBox(width: 12),
              SizedBox(width: 170, child: wrong.isEmpty ? const SizedBox.shrink() : recField),
            ]),
    );
  }
}

/// One row of a wide table: (child, fixed width or null, flex, right-aligned).
class _Cells extends StatelessWidget {
  const _Cells({required this.cells, this.header = false});
  final List<(Widget, double?, int, bool)> cells;
  final bool header;
  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: header ? 10 : 8),
      child: Row(children: [
        for (final (child, width, flex, right) in cells)
          () {
            final c = Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child),
            );
            return width != null ? SizedBox(width: width, child: c) : Expanded(flex: flex == 0 ? 1 : flex, child: c);
          }(),
      ]),
    );
    return header ? DefaultTextStyle.merge(style: context.text.labelMedium!.copyWith(color: context.sis.muted), child: row) : row;
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.note});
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
