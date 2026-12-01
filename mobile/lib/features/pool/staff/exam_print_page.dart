import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../core/json.dart';
import '../../../core/platform.dart' as platform;
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_messages.dart';
import '../pool_util.dart';
import 'exam_pdf.dart';

/// Printable exam form or answer key, full screen: …/staff/exams/:id/print/:form[?key=1].
///
/// The page shows the sheet as it will print and makes a PDF of it (bundled fonts embedded). Phones and desktop
/// builds open the system print dialog; in the browser the PDF is downloaded and printed from there (the server's
/// content-security policy does not let the page start the browser's print dialog for a generated PDF).
class ExamPrintPage extends StatefulWidget {
  const ExamPrintPage({super.key, required this.courseId, required this.examId, required this.form, this.showKey = false});
  final int courseId;
  final int examId;
  final int form;
  final bool showKey;
  @override
  State<ExamPrintPage> createState() => _ExamPrintPageState();
}

class _ExamPrintPageState extends State<ExamPrintPage> {
  ExamSheet? _sheet;
  String _error = '';
  Future<Uint8List>? _pdf;

  String get _examPath => '/courses/${widget.courseId}/pool/staff/exams/${widget.examId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = '');
    try {
      final formF = poolApi.examForm(widget.courseId, widget.examId, widget.form);
      // The course line is a nicety: the sheet prints without it.
      PoolMe? me;
      try {
        me = await PoolSession.load(widget.courseId);
      } catch (_) {}
      final form = await formF;
      if (!mounted) return;
      setState(() => _sheet = ExamSheet(form: form, showKey: widget.showKey, courseLine: me == null ? '' : '${me.code} ${me.name} · ${me.term}'));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<Uint8List> _bytes() => _pdf ??= buildExamPdf(_sheet!);

  Future<void> _print() async {
    final sheet = _sheet!;
    try {
      final bytes = await _bytes();
      if (kIsWeb) {
        await platform.saveFile(sheet.fileName, bytes, 'application/pdf');
      } else {
        await Printing.layoutPdf(onLayout: (_) async => bytes, name: sheet.documentTitle);
      }
    } catch (e) {
      _pdf = null;
      if (mounted) showToast(context, 'The PDF could not be made. / PDF oluşturulamadı.', error: true);
    }
  }

  Future<void> _share() async {
    final sheet = _sheet!;
    try {
      await platform.saveFile(sheet.fileName, await _bytes(), 'application/pdf');
    } catch (e) {
      _pdf = null;
      if (mounted) showToast(context, 'The PDF could not be made. / PDF oluşturulamadı.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sheet = _sheet;
    return PageScaffold(
      title: sheet?.documentTitle ?? PmExam.print,
      backTo: _examPath,
      maxWidth: 860,
      child: sheet == null
          ? (_error.isEmpty ? const LoadingView() : ErrorView(message: _error, onRetry: _load))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                BusyButton(onPressed: _print, icon: kIsWeb ? Icons.download : Icons.print_outlined, label: kIsWeb ? PmPrint.downloadBtn : PmPrint.printBtn),
                if (!kIsWeb) BusyButton(onPressed: _share, outlined: true, icon: Icons.ios_share, label: PmPrint.shareBtn),
                TextButton(onPressed: () => context.canPop() ? context.pop() : context.go(_examPath), child: const Text(PmPrint.back)),
              ]),
              const SizedBox(height: 14),
              _Paper(sheet: sheet),
            ]),
    );
  }
}

/// The sheet on screen: black on white like the paper, whatever the theme.
class _Paper extends StatelessWidget {
  const _Paper({required this.sheet});
  final ExamSheet sheet;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF000000);
    const body = TextStyle(fontFamily: 'Plex', fontSize: 14.5, height: 1.4, color: ink);
    const h1 = TextStyle(fontFamily: 'Plex', fontSize: 20, height: 1.2, fontWeight: FontWeight.w700, color: ink);
    final compact = context.isCompact;

    Widget head(List<Widget> children) => Container(
          padding: const EdgeInsets.only(bottom: 8),
          margin: const EdgeInsets.only(bottom: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ink, width: 2))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        );
    Widget blank(String label, double width) => Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(label, style: body),
          Container(width: width, height: 18, margin: const EdgeInsets.only(left: 4), decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ink)))),
        ]);

    final List<Widget> content;
    if (sheet.showKey) {
      content = [
        head([Text(sheet.heading, style: h1), const SizedBox(height: 4), const Text(PmPrint.keyNote, style: body)]),
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth < 420 ? 3 : keyColumns;
          final w = box.maxWidth / cols;
          return Wrap(children: [
            for (final q in sheet.questions)
              SizedBox(
                width: w,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text.rich(TextSpan(style: body.copyWith(fontSize: 16), children: [
                    TextSpan(text: '${q.integer('number')}. ', style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: '${q.str('correct')} '),
                    TextSpan(text: '(#${q.integer('question_id')})', style: const TextStyle(fontSize: 12, color: Color(0xFF777777))),
                  ])),
                ),
              ),
          ]);
        }),
      ];
    } else {
      content = [
        head([
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(sheet.title, style: h1)),
            const SizedBox(width: 12),
            Text('Form ${sheet.form}', style: h1),
          ]),
          if (sheet.courseLine.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(sheet.courseLine, style: body)),
          const SizedBox(height: 12),
          Wrap(spacing: 14, runSpacing: 8, children: [blank(PmPrint.name, 180), blank(PmPrint.studentNo, 120), blank(PmPrint.signature, 120)]),
          const SizedBox(height: 8),
          Text(PmPrint.intro(sheet.questions.length), style: body),
        ]),
        for (final q in sheet.questions)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(style: body, children: [
                TextSpan(text: '${q.integer('number')}. ', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: q.str('stem')),
              ])),
              Padding(
                padding: const EdgeInsets.only(left: 18, top: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (i, text) in q.strings('options').indexed)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('${i < letters.length ? letters[i] : '${i + 1}'}) $text', style: body)),
                ]),
              ),
            ]),
          ),
      ];
    }

    return Container(
      padding: EdgeInsets.all(compact ? 18 : 36),
      decoration: BoxDecoration(color: const Color(0xFFFFFFFF), border: Border.all(color: context.sis.line), borderRadius: BorderRadius.circular(4)),
      child: SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: content)),
    );
  }
}
