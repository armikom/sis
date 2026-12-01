import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/html.dart';
import '../../ui/topics.dart';
import '../../ui/widgets.dart';
import 'my_course_page.dart' show formatDay;
import 'my_result_logic.dart';
import 'result_pdf.dart';

/// The student's review of one published exam: the score next to the class figures, what to review (topics of the
/// missed questions, tappable), then every question with my answer, the options (class bars, key and my choice
/// marked, rationales), the explanation and its topics.
class MyResultPage extends StatefulWidget {
  const MyResultPage({super.key, required this.courseId, required this.examId, this.initial});
  final int courseId, examId;

  /// The answer of the server when it is already at hand (widget tests); otherwise the page loads it.
  final Json? initial;
  @override
  State<MyResultPage> createState() => _MyResultPageState();
}

class _MyResultPageState extends State<MyResultPage> {
  Json? _result;
  ResultView _view = const ResultView();
  String? _error;
  bool _notPublished = false;
  bool _onlyMissed = false;
  bool _mostMissed = false;

  /// Questions (by position) whose every rationale is shown, not only the key's and my choice's.
  final Set<int> _allReasons = {};

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _result = initial;
      _view = resultView(initial);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final r = await api.getMap('/api/courses/${widget.courseId}/my-results/${widget.examId}');
      if (!mounted) return;
      setState(() {
        _result = r;
        _view = resultView(r);
        _error = null;
        _notPublished = false;
      });
    } catch (e) {
      if (!mounted) return;
      final missing = e is ApiException && (e.isNotFound || e.code == 'HTTP_404' || e.code == 'NOT_FOUND');
      setState(() {
        _notPublished = missing;
        _error = missing ? 'Bu sınavın sonuçları henüz açıklanmadı.' : errorText(e);
      });
    }
  }

  String get _courseCode => auth.course(widget.courseId)?.code ?? '';

  List<ResultQuestion> get _shown {
    final list = _onlyMissed ? _view.questions.where((q) => q.missed).toList() : _view.questions;
    return _mostMissed ? mostMissedFirst(list) : list;
  }

  Future<void> _print() async {
    final r = _result;
    if (r == null) return;
    final me = auth.me;
    await guard(
      context,
      () => printResult(
        result: r,
        questions: _shown,
        showGroupHeads: !_mostMissed,
        courseCode: _courseCode,
        // Student line on the printed copy: number and name as the sign-in knows them.
        student: me == null ? '' : [me.studentNo, me.fullName].where((s) => s != null && s.isNotEmpty).join(' · '),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final backTo = '/courses/${widget.courseId}';
    if (r == null) {
      return PageScaffold(
        title: 'Sınav değerlendirmesi',
        subtitle: _courseCode,
        backTo: backTo,
        child: _error == null
            ? const LoadingView()
            : _notPublished
                ? EmptyView(
                    message: _error!,
                    icon: Icons.hourglass_empty,
                    action: OutlinedButton(onPressed: () => context.go(backTo), child: const Text('Sınav sonuçlarım')),
                  )
                : ErrorView(
                    message: _error!,
                    onRetry: () {
                      setState(() => _error = null);
                      _load();
                    }),
      );
    }

    final shown = _shown;
    final day = formatDay(r.strOrNull('examDate'));
    final items = <Widget>[
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Notice(_error!, tone: Tone.danger)),
      _ScoreCard(result: r, view: _view),
      const SizedBox(height: 10),
      _ReviewCard(view: _view),
      _QuestionsHead(
        view: _view,
        onlyMissed: _onlyMissed,
        mostMissed: _mostMissed,
        onOnlyMissed: (v) => setState(() => _onlyMissed = v),
        onMostMissed: (v) => setState(() => _mostMissed = v),
      ),
      if (shown.isEmpty)
        Card(child: EmptyView(message: _onlyMissed ? 'Yanlış yaptığınız soru yok. Tebrikler!' : 'Gösterilecek soru yok.', icon: _onlyMissed ? Icons.emoji_events_outlined : Icons.inbox_outlined)),
      for (final q in shown) ...[
        // Group stem before the group's first question; hidden when the list is re-sorted by class misses.
        if (!_mostMissed && q.groupHead != null) _GroupCard(group: q.groupHead!),
        _QuestionCard(
          key: ValueKey('q-${q.position}'),
          question: q,
          allReasons: _allReasons.contains(q.position),
          onToggleReasons: () => setState(() {
            if (!_allReasons.remove(q.position)) _allReasons.add(q.position);
          }),
        ),
      ],
    ];

    final pad = context.isCompact ? 16.0 : 24.0;
    return PageScaffold(
      title: 'Sınav değerlendirmesi',
      subtitle: ['$_courseCode ${r.str('title')}'.trim(), if (day.isNotEmpty) day].join(' · '),
      backTo: backTo,
      actions: [IconButton(tooltip: 'Yazdır / PDF', icon: const Icon(Icons.print_outlined), onPressed: _print)],
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(pad, 8, pad, 40),
          itemCount: items.length,
          itemBuilder: (context, i) => Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 960), child: SizedBox(width: double.infinity, child: items[i])),
          ),
        ),
      ),
    );
  }
}

/* ---------- score ---------- */

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.result, required this.view});
  final Json result;
  final ResultView view;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final points = result.number('points');
    final max = result.number('maxPoints');
    final myPercent = max > 0 ? (points / max * 100).round() : null;
    final stats = jsonObject(result, 'stats');
    final average = stats?.numOrNull('average');
    final median = stats?.numOrNull('median');
    final participants = stats?.integer('participants') ?? 0;
    int count(QuestionStatus s) => view.questions.where((q) => q.status == s).length;
    final right = count(QuestionStatus.right), wrong = count(QuestionStatus.wrong), partial = count(QuestionStatus.partial);
    final diff = average == null ? null : points - average;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('PUANINIZ', style: context.text.labelSmall),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: fmtNum(points), style: mono(context, size: 44, weight: FontWeight.w600, color: c.primary)),
                  TextSpan(text: ' / ${fmtNum(max)}', style: mono(context, size: 20, color: c.muted)),
                ])),
              ),
            ),
            if (myPercent != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8, left: 8),
                child: Text('%$myPercent', style: mono(context, size: 22, weight: FontWeight.w600)),
              ),
          ]),
          const SizedBox(height: 10),
          _ScoreBar(points: points, max: max, average: average, median: median),
          if (stats != null) ...[
            const SizedBox(height: 12),
            AutoGrid(minItemWidth: 130, gap: 8, children: [
              _Figure(label: 'Sınıf ortalaması', value: fmtNum(average), hint: '$participants öğrenci', marker: c.ink),
              _Figure(label: 'Ortanca', value: fmtNum(median), hint: '/ ${fmtNum(max)}', marker: c.purple),
              if (diff != null)
                _Figure(
                  label: 'Ortalamaya göre',
                  value: '${diff > 0 ? '+' : ''}${fmtNum(diff)}',
                  hint: diff >= 0 ? 'ortalamanın üstünde' : 'ortalamanın altında',
                  valueColor: diff >= 0 ? c.success : c.warning,
                ),
            ]),
          ],
          if (right + wrong + partial > 0) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (right > 0) Pill('$right doğru', tone: Tone.success, icon: Icons.check),
              if (wrong > 0) Pill('$wrong yanlış', tone: Tone.danger, icon: Icons.close),
              if (partial > 0) Pill('$partial kısmi', tone: Tone.warning, icon: Icons.timelapse),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, required this.hint, this.marker, this.valueColor});
  final String label, value, hint;
  final Color? marker, valueColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: context.sis.paper, borderRadius: BorderRadius.circular(10), border: Border.all(color: context.sis.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            if (marker != null) ...[Container(width: 3, height: 12, color: marker), const SizedBox(width: 6)],
            Flexible(child: Text(label, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ]),
          const SizedBox(height: 2),
          Text(value, style: mono(context, size: 20, weight: FontWeight.w600, color: valueColor)),
          Text(hint, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      );
}

/// My score as a filled track with ticks for the class average and median.
class _ScoreBar extends StatelessWidget {
  const _ScoreBar({required this.points, required this.max, this.average, this.median});
  final double points, max;
  final double? average, median;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    double at(double v) => max > 0 ? (v / max).clamp(0.0, 1.0) : 0.0;
    return Semantics(
      label: 'Puanınız ${fmtNum(points)} / ${fmtNum(max)}'
          '${average != null ? ', sınıf ortalaması ${fmtNum(average)}' : ''}${median != null ? ', ortanca ${fmtNum(median)}' : ''}',
      child: SizedBox(
        height: 22,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          Widget tick(double v, Color color) => Positioned(
                left: (at(v) * w - 1.5).clamp(0.0, w - 3),
                top: 0,
                bottom: 0,
                child: Container(width: 3, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
              );
          return Stack(children: [
            Positioned(
              left: 0,
              right: 0,
              top: 6,
              bottom: 6,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Stack(children: [
                  Positioned.fill(child: ColoredBox(color: c.line)),
                  Positioned(left: 0, top: 0, bottom: 0, width: at(points) * w, child: ColoredBox(color: c.primary)),
                ]),
              ),
            ),
            if (median != null) tick(median!, c.purple),
            if (average != null) tick(average!, c.ink),
          ]);
        }),
      ),
    );
  }
}

/* ---------- what to review ---------- */

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.view});
  final ResultView view;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final Widget body;
    if (!view.hasTopics) {
      body = Text('Bu sınavın sorularına henüz konu bağlanmadı.', style: context.text.bodyMedium!.copyWith(color: c.muted));
    } else if (view.reviewTopics.isEmpty) {
      body = Text(view.missedCount > 0 ? 'Bu sınavın sorularına henüz konu bağlanmadı.' : 'Yanlış yaptığınız soru yok. Tebrikler!',
          style: context.text.bodyMedium!.copyWith(color: c.muted));
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Yanlış yaptığınız soruların konuları. Bir konuya dokunarak metnini açabilirsiniz.', style: context.text.bodySmall),
        const SizedBox(height: 6),
        for (var i = 0; i < view.reviewTopics.length; i++) ...[
          if (i > 0) const Divider(),
          _ReviewRow(row: view.reviewTopics[i]),
        ],
      ]);
    }
    return SectionCard(title: 'Tekrar edilecek konular / What to review', padding: const EdgeInsets.fromLTRB(16, 8, 16, 14), child: body);
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.row});
  final ReviewTopicRow row;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final ok = row.missed == 0;
    final share = row.total > 0 ? row.missed / row.total : 0.0;
    return Opacity(
      opacity: ok ? 0.75 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TopicChips([row.topic]),
          const SizedBox(height: 5),
          Row(children: [
            Icon(ok ? Icons.check_circle_outline : Icons.error_outline, size: 15, color: ok ? c.success : c.danger),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                ok ? '${row.total} sorunun hepsi doğru' : '${row.total} sorudan ${row.missed} tanesi yanlış',
                style: context.text.bodySmall!.copyWith(color: ok ? c.success : c.danger),
              ),
            ),
            if (!ok)
              SizedBox(
                width: 64,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(value: share.clamp(0.0, 1.0), minHeight: 5, backgroundColor: c.line, color: c.danger),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/* ---------- questions ---------- */

class _QuestionsHead extends StatelessWidget {
  const _QuestionsHead({required this.view, required this.onlyMissed, required this.mostMissed, required this.onOnlyMissed, required this.onMostMissed});
  final ResultView view;
  final bool onlyMissed, mostMissed;
  final ValueChanged<bool> onOnlyMissed, onMostMissed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text('Sorular', style: context.text.titleLarge),
            Wrap(spacing: 8, runSpacing: 6, children: [
              FilterChip(label: Text('Yalnızca yanlışlar (${view.missedCount})'), selected: onlyMissed, onSelected: onOnlyMissed),
              if (view.hasQuestionStats) FilterChip(label: const Text('En çok yanlış yapılanlar'), selected: mostMissed, onSelected: onMostMissed),
            ]),
          ],
        ),
      );
}

/// Question or group text: the rich HTML when present, else the plain text with code blocks.
class _Content extends StatelessWidget {
  const _Content({this.html, this.text});
  final String? html, text;
  @override
  Widget build(BuildContext context) => hasRichContent(html) ? HtmlView(sanitizeHtml(html)) : PlainQuestionText(text);
}

/// A card with a coloured stripe on its left edge.
class _StripeCard extends StatelessWidget {
  const _StripeCard({required this.color, required this.child, this.background, this.margin = EdgeInsets.zero});
  final Color color;
  final Color? background;
  final Widget child;
  final EdgeInsetsGeometry margin;
  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: Card(
          clipBehavior: Clip.antiAlias,
          color: background,
          child: DecoratedBox(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 4))),
            child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 14), child: child),
          ),
        ),
      );
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.group});
  final Json group;
  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return _StripeCard(
      color: c.primary,
      background: c.primarySoft,
      margin: const EdgeInsets.only(top: 10, bottom: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('Soru ${group.str('label')}', style: context.text.titleMedium),
          const SizedBox(width: 8),
          Text('· Soru grubu', style: context.text.bodySmall),
        ]),
        const SizedBox(height: 6),
        _Content(html: group.strOrNull('html'), text: group.strOrNull('text')),
      ]),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({super.key, required this.question, required this.allReasons, required this.onToggleReasons});
  final ResultQuestion question;
  final bool allReasons;
  final VoidCallback onToggleReasons;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final q = question;
    final stripe = switch (q.status) {
      QuestionStatus.right => c.success,
      QuestionStatus.wrong => c.danger,
      QuestionStatus.partial => c.warning,
      QuestionStatus.none => c.line,
    };
    final mine = (q.myAnswer ?? '').trim();
    final isChoice = q.type == 'CHOICE';
    final key = q.correctChoice ?? '';
    final st = q.statsView;
    final shareText = correctShareText(st?.correctShare);
    final explanation = (q.explanation ?? '').trim();
    // Some rationale is hidden by default (it belongs to neither the key nor my choice).
    final hiddenReasons = q.optionRows.any((o) => o.rationale != null && !o.correct && !o.mine);

    return _StripeCard(
      color: stripe,
      margin: EdgeInsets.only(top: 8, left: q.groupId != null ? 14 : 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
          Text('Soru ${q.printed}', style: context.text.titleMedium),
          switch (q.status) {
            QuestionStatus.right => const Pill('Doğru', tone: Tone.success, icon: Icons.check),
            QuestionStatus.wrong => const Pill('Yanlış', tone: Tone.danger, icon: Icons.close),
            QuestionStatus.partial => const Pill('Kısmi', tone: Tone.warning, icon: Icons.timelapse),
            QuestionStatus.none => const SizedBox.shrink(),
          },
          if (isChoice && mine.isEmpty) const Pill('Boş'),
          Text.rich(TextSpan(children: [
            TextSpan(text: 'Puan: ', style: context.text.bodySmall),
            TextSpan(text: q.points == null ? '—' : fmtNum(q.points), style: mono(context, size: 14, weight: FontWeight.w600)),
            TextSpan(text: ' / ${fmtNum(q.maxPoints)}', style: mono(context, size: 13, color: c.muted)),
          ])),
        ]),
        if (st != null) ...[
          const SizedBox(height: 4),
          Wrap(spacing: 12, runSpacing: 2, children: [
            if (shareText != null) Text(shareText, style: context.text.bodySmall),
            if (st.averagePoints != null && !isChoice) Text('Sınıf ortalaması: ${fmtNum(st.averagePoints)} / ${fmtNum(q.maxPoints)}', style: context.text.bodySmall),
            Text('${st.answered} öğrenci yanıtladı', style: context.text.bodySmall),
          ]),
        ],
        const SizedBox(height: 8),
        _Content(html: q.html, text: q.text),
        if (q.optionRows.isNotEmpty) ...[
          const SizedBox(height: 8),
          Semantics(
            label: 'Seçenekler',
            container: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final o in q.optionRows) _OptionTile(option: o, showRationale: o.correct || o.mine || allReasons),
            ]),
          ),
          if (st?.blank != null && st!.blank! > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('Boş bırakan: %${percent(st.blankShare) ?? 0} · ${st.blank}', style: context.text.bodySmall),
            ),
          if (hiddenReasons)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onToggleReasons,
                icon: Icon(allReasons ? Icons.unfold_less : Icons.unfold_more, size: 18),
                label: Text(allReasons ? 'Diğer açıklamaları gizle' : 'Tüm açıklamaları göster'),
              ),
            ),
          if (mine.isEmpty && isChoice)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('Cevabınız: Boş', style: context.text.bodySmall)),
        ] else if (isChoice || key.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            _AnswerChip(
              label: 'Cevabınız',
              value: mine.isEmpty ? 'Boş' : mine,
              tone: q.correct == true ? Tone.success : (q.correct == false ? Tone.danger : Tone.neutral),
            ),
            if (key.isNotEmpty) _AnswerChip(label: 'Doğru cevap', value: key, tone: Tone.success),
          ]),
        ] else if (mine.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: c.paper, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cevabınız', style: context.text.bodySmall),
              const SizedBox(height: 2),
              SelectableText(q.myAnswer!, style: context.text.bodyMedium),
            ]),
          ),
        ],
        if (explanation.isNotEmpty) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 10, 10),
              decoration: BoxDecoration(color: c.primarySoft, border: Border(left: BorderSide(color: c.primary, width: 3))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.lightbulb_outline, size: 15, color: c.primary),
                  const SizedBox(width: 5),
                  Text('Cevap açıklaması', style: context.text.labelMedium!.copyWith(color: c.primary, fontWeight: FontWeight.w600)),
                ]),
                const SizedBox(height: 4),
                Text(q.explanation!, style: context.text.bodyMedium),
              ]),
            ),
          ),
        ],
        if (q.topicList.isNotEmpty) ...[const SizedBox(height: 10), TopicChips(q.topicList)],
      ]),
    );
  }
}

class _AnswerChip extends StatelessWidget {
  const _AnswerChip({required this.label, required this.value, required this.tone});
  final String label, value;
  final Tone tone;
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = toneColors(context, tone);
    final neutral = tone == Tone.neutral;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: neutral ? context.sis.line : fg)),
      child: Text.rich(TextSpan(children: [
        TextSpan(text: '$label: ', style: context.text.bodyMedium!.copyWith(color: neutral ? context.sis.ink : fg)),
        TextSpan(text: value, style: mono(context, size: 14, weight: FontWeight.w600, color: neutral ? context.sis.ink : fg)),
      ])),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.option, required this.showRationale});
  final OptionRow option;
  final bool showRationale;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final o = option;
    final mineWrong = o.mine && !o.correct;
    final border = o.correct ? c.success : (mineWrong ? c.danger : c.line);
    final bg = o.correct ? c.successSoft : (mineWrong ? c.dangerSoft : c.surface);
    final barColor = o.correct ? c.success : (mineWrong ? c.danger : c.muted);
    final pct = percent(o.share) ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: border, width: o.correct || mineWrong ? 1.4 : 1)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 24, child: Text(o.letter, style: mono(context, size: 15, weight: FontWeight.w600))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (o.text != null) Text(o.text!, style: context.text.bodyMedium),
            if (o.correct || o.mine)
              Padding(
                padding: EdgeInsets.only(top: o.text != null ? 5 : 0),
                child: Wrap(spacing: 5, runSpacing: 4, children: [
                  if (o.correct) const Pill('Doğru cevap', tone: Tone.success, icon: Icons.check),
                  if (o.mine) Pill('Sizin cevabınız', tone: o.correct ? Tone.info : Tone.danger, icon: Icons.radio_button_checked),
                ]),
              ),
            if (o.share != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Semantics(
                  label: '${o.letter}: %$pct, ${o.count}',
                  excludeSemantics: true,
                  child: Row(children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(value: o.share!.clamp(0.0, 1.0), minHeight: 7, backgroundColor: c.line, color: barColor),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(width: 74, child: Text('%$pct · ${o.count}', textAlign: TextAlign.right, style: mono(context, size: 12, color: c.muted))),
                  ]),
                ),
              ),
            if (o.rationale != null && showRationale)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(o.rationale!, style: context.text.bodySmall!.copyWith(height: 1.4)),
              ),
          ]),
        ),
      ]),
    );
  }
}
