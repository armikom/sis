import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/platform.dart' as platform;
import '../../ui/widgets.dart';
import 'exam_api.dart';
import 'exam_widgets.dart';
import 'export_logic.dart' show asciiSlug;
import 'models.dart';
import 'sheets_logic.dart';
import 'sheets_pdf.dart';

/// Printable per-student exam report (docs/11-EXAMS.md §4.5): for each student the questions (with group stems and
/// rich content), the given answer, the key, right/wrong and points; one student per page run. Staff only.
/// `?student=` shows one student only.
class ExamSheetsPage extends StatefulWidget {
  const ExamSheetsPage({super.key, required this.examId, this.student});
  final int examId;
  final String? student;
  @override
  State<ExamSheetsPage> createState() => _ExamSheetsPageState();
}

class _ExamSheetsPageState extends State<ExamSheetsPage> {
  Exam? _exam;
  List<ExamResult> _results = const [];
  List<RosterEntry> _roster = const [];
  String? _error;
  late String _selected = (widget.student ?? '').trim();
  bool _showOptions = true;
  bool _showExplanation = false;
  bool _onlyWrong = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final exam = await fetchExam(widget.examId);
      if (!mounted) return;
      setState(() => _exam = exam);
      final both = await Future.wait<dynamic>([
        fetchRoster(exam.courseId).catchError((Object _) => <RosterEntry>[]),
        fetchResults(widget.examId),
      ]);
      if (!mounted) return;
      setState(() {
        _roster = both[0] as List<RosterEntry>;
        _results = both[1] as List<ExamResult>;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  List<StudentSheet> get _sheets => _exam == null ? const [] : buildSheets(_exam!, _results, _roster, _selected.isEmpty ? null : _selected);

  String _nameOf(ExamResult r) {
    for (final x in _roster) {
      if (x.studentNo == r.studentNo && x.fullName.isNotEmpty) return x.fullName;
    }
    return r.fullName;
  }

  Future<Uint8List> _pdf() => buildSheetsPdf(_exam!, _sheets, showOptions: _showOptions, showExplanation: _showExplanation, onlyWrong: _onlyWrong);

  String get _fileName {
    final e = _exam!;
    final parts = [asciiSlug(e.courseCode), asciiSlug(e.title), if (_selected.isNotEmpty) asciiSlug(_selected)].where((p) => p.isNotEmpty);
    return 'dokum_${parts.isEmpty ? e.id : parts.join('_')}.pdf';
  }

  /// Hands the PDF to the system print dialog (phones, desktop apps).
  Future<void> _print() async {
    try {
      await Printing.layoutPdf(name: _fileName, onLayout: (_) => _pdf());
    } catch (_) {
      if (mounted) showToast(context, 'Yazdırma başlatılamadı. PDF olarak indirmeyi deneyin.', error: true);
    }
  }

  Future<void> _download() async {
    try {
      await platform.saveFile(_fileName, await _pdf(), 'application/pdf');
      if (mounted) showToast(context, kIsWeb ? 'PDF indirildi; açıp yazdırabilirsiniz.' : 'PDF kaydedildi.');
    } catch (_) {
      if (mounted) showToast(context, 'PDF oluşturulamadı.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _exam;
    final pad = context.isCompact ? 16.0 : 24.0;
    Widget framed(Widget child) => Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 960), child: child));
    final sheets = _sheets;
    return PageScaffold(
      title: 'Öğrenci dökümleri',
      subtitle: e == null ? null : '${e.courseCode} · ${e.title} · ${_results.length} sonuç',
      backTo: '/t/exams/${widget.examId}',
      body: e == null
          ? (_error != null
              ? ErrorView(
                  message: _error!,
                  onRetry: () {
                    setState(() => _error = null);
                    _load();
                  })
              : const LoadingView())
          : ListView.builder(
              padding: EdgeInsets.fromLTRB(pad, 8, pad, 40),
              itemCount: sheets.length + 1,
              itemBuilder: (context, i) => framed(i == 0 ? _controls(e, sheets) : Padding(padding: const EdgeInsets.only(top: 14), child: _SheetCard(exam: e, sheet: sheets[i - 1], showOptions: _showOptions, showExplanation: _showExplanation, onlyWrong: _onlyWrong))),
            ),
    );
  }

  Widget _controls(Exam e, List<StudentSheet> sheets) {
    final sorted = [..._results]..sort((a, b) => compareStudentNo(a.studentNo, b.studentNo));
    final known = sorted.any((r) => r.studentNo == _selected);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_error!, tone: Tone.danger)),
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
            key: ValueKey('student-$known-${sorted.length}'),
            initialValue: known ? _selected : '',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Öğrenci', isDense: true),
            items: [
              DropdownMenuItem(value: '', child: Text('Tümü (${_results.length})')),
              for (final r in sorted) DropdownMenuItem(value: r.studentNo, child: Text('${r.studentNo} — ${_nameOf(r)}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _selected = v ?? ''),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 4, runSpacing: 0, children: [
            _toggle('Seçenek metinleri', _showOptions, (v) => setState(() => _showOptions = v)),
            _toggle('Cevap açıklamaları', _showExplanation, (v) => setState(() => _showExplanation = v)),
            _toggle('Yalnızca yanlış/boş', _onlyWrong, (v) => setState(() => _onlyWrong = v)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            // In the browser the server's content policy does not allow the print frame; the PDF is downloaded instead.
            if (!kIsWeb) BusyButton(onPressed: sheets.isEmpty ? null : _print, label: 'Yazdır', icon: Icons.print_outlined),
            BusyButton(onPressed: sheets.isEmpty ? null : _download, label: kIsWeb ? 'PDF indir (yazdırmak için)' : 'PDF kaydet', icon: Icons.picture_as_pdf_outlined, outlined: !kIsWeb),
          ]),
        ]),
      ),
      if (!e.published)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Notice('Sınav yayınlanmadı: döküm cevap anahtarını içerir, yalnızca öğretim üyesi görür. Öğrencilerin kendi dökümünü sistemde görmesi için sınavı yayınlayın.', tone: Tone.warning),
        ),
      if (sheets.isEmpty) EmptyView(message: _selected.isNotEmpty && _results.isNotEmpty ? 'Bu öğrenci için girilmiş sonuç yok.' : 'Bu sınav için girilmiş sonuç yok.'),
    ]);
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onChanged(!value),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
          Flexible(child: Text(label, style: context.text.bodyMedium)),
          const SizedBox(width: 10),
        ]),
      );
}

class _SheetCard extends StatelessWidget {
  const _SheetCard({required this.exam, required this.sheet, required this.showOptions, required this.showExplanation, required this.onlyWrong});
  final Exam exam;
  final StudentSheet sheet;
  final bool showOptions, showExplanation, onlyWrong;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final s = sheet;
    final items = visibleItems(s, onlyWrong: onlyWrong);
    final who = Column(crossAxisAlignment: context.isCompact ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [
      Text.rich(TextSpan(children: [
        TextSpan(text: s.studentNo, style: mono(context, weight: FontWeight.w700)),
        TextSpan(text: '  ${s.fullName}'),
        if ((s.form ?? '').isNotEmpty) TextSpan(text: ' · Form ${s.form}', style: context.text.bodySmall),
      ])),
      Text.rich(TextSpan(children: [
        TextSpan(text: formatNumber(s.total), style: mono(context, size: 18, weight: FontWeight.w700)),
        TextSpan(text: ' / ${formatNumber(s.max)}', style: mono(context, size: 14)),
        if (s.percent != null) TextSpan(text: '  (${formatPercent(s.percent)})', style: context.text.bodySmall),
      ])),
      if (s.correct + s.wrong + s.blank > 0)
        Text.rich(TextSpan(style: context.text.bodySmall, children: [
          TextSpan(text: 'Doğru ${s.correct}', style: TextStyle(color: c.success)),
          const TextSpan(text: ' · '),
          TextSpan(text: 'Yanlış ${s.wrong}', style: TextStyle(color: c.danger)),
          TextSpan(text: ' · Boş ${s.blank}'),
        ])),
    ]);
    final head = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${exam.courseCode} — ${exam.courseName}', style: context.text.bodySmall),
      Text('${exam.title}${exam.examDate != null ? ' · ${formatExamDate(exam.examDate)}' : ''}', style: context.text.titleMedium),
    ]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (context.isCompact) ...[head, const SizedBox(height: 8), who] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: head), const SizedBox(width: 16), who]),
          Divider(height: 24, thickness: 2, color: c.ink),
          if (items.isEmpty) Text(onlyWrong ? 'Yanlış ya da boş soru yok.' : 'Bu sınavda soru yok.', style: context.text.bodySmall),
          for (final it in items) ...[
            if (it.groupHead != null) _group(context, it.groupHead!),
            _item(context, it),
          ],
        ]),
      ),
    );
  }

  Widget _group(BuildContext context, ExamGroup g) => AccentBox(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        barWidth: 4,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '${g.label}. ', style: mono(context, weight: FontWeight.w700)),
            TextSpan(text: 'Soru grubu', style: context.text.bodySmall),
          ])),
          QuestionContent(html: g.html, text: g.text),
        ]),
      );

  Widget _answerChip(BuildContext context, String label, String value, Tone tone) {
    final (fg, bg) = toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6), border: Border.all(color: tone == Tone.neutral ? context.sis.line : fg)),
      child: Text.rich(TextSpan(style: context.text.bodyMedium!.copyWith(color: tone == Tone.neutral ? context.sis.ink : fg), children: [
        TextSpan(text: '$label: '),
        TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ])),
    );
  }

  Widget _item(BuildContext context, SheetItem it) {
    final c = context.sis;
    final q = it.question;
    final tone = switch (it.status) {
      ItemStatus.right => Tone.success,
      ItemStatus.wrong => Tone.danger,
      ItemStatus.partial => Tone.warning,
      ItemStatus.blank || ItemStatus.ungraded => Tone.info,
    };
    final expl = (q.explanation ?? '').trim();
    return Container(
      margin: EdgeInsets.only(left: q.groupId != null ? 14 : 0, bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: c.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${it.label}.', style: mono(context, weight: FontWeight.w700)),
            const SizedBox(width: 8),
            Pill(itemStatusText[it.status]!, tone: tone),
          ]),
          Text.rich(TextSpan(style: context.text.bodySmall, children: [
            const TextSpan(text: 'Puan: '),
            TextSpan(text: it.points == null ? '—' : formatNumber(it.points), style: mono(context, size: 13, weight: FontWeight.w700)),
            TextSpan(text: ' / ${formatNumber(q.maxPoints)}', style: mono(context, size: 13)),
          ])),
        ]),
        const SizedBox(height: 4),
        QuestionContent(html: q.html, text: q.text),
        if (q.isChoice) ...[
          if (showOptions && it.options.any((o) => o.text != null)) ...[
            const SizedBox(height: 6),
            for (final o in it.options)
              Container(
                margin: const EdgeInsets.only(bottom: 3),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: o.correct ? c.successSoft : (o.mine ? c.dangerSoft : null),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: o.correct ? c.success : (o.mine ? c.danger : c.line)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 22, child: Text(o.letter, style: mono(context, weight: FontWeight.w700))),
                  Expanded(child: Text(o.text ?? '', style: context.text.bodyMedium)),
                  if (o.correct) Padding(padding: const EdgeInsets.only(left: 6), child: Text('doğru', style: context.text.labelMedium!.copyWith(color: c.success))),
                  if (o.mine) Padding(padding: const EdgeInsets.only(left: 6), child: Text('verilen', style: context.text.labelMedium!.copyWith(color: c.primary))),
                ]),
              ),
          ],
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            _answerChip(context, 'Verilen cevap', it.answer ?? 'Boş',
                it.status == ItemStatus.right ? Tone.success : (it.status == ItemStatus.wrong || it.status == ItemStatus.blank ? Tone.danger : Tone.neutral)),
            if ((q.correctChoice ?? '').isNotEmpty) _answerChip(context, 'Doğru cevap', q.correctChoice!, Tone.success),
          ]),
        ] else if (q.type == 'OPEN') ...[
          const SizedBox(height: 6),
          Text('Cevap:', style: context.text.bodySmall),
          Text(it.answer ?? '—', style: context.text.bodyMedium),
        ],
        if (showExplanation && expl.isNotEmpty)
          AccentBox(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            barWidth: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Açıklama:', style: context.text.labelMedium),
              Text(expl, style: context.text.bodyMedium),
            ]),
          ),
      ]),
    );
  }
}
