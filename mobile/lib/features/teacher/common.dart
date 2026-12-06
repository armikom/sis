import 'package:material_ui/material_ui.dart';

import '../../ui/widgets.dart';
import 'course_student_logic.dart';

/* Labels shared by the staff screens (frontend: shared/flag-labels.ts, shared/messages.ts). */

const flagLabels = <String, String>{
  'LATENCY_HIGH': 'Yüksek gecikme',
  'SCREEN_SUSPECT': 'Ekran şüphesi',
  'NO_FRAME': 'Kare yok',
  'NO_SELFIE': 'Selfie yok',
  'CLOCK_POOR': 'Saat zayıf',
  'CLOCK_INCONSISTENT': 'Saat tutarsız',
  'GEO_OUTSIDE': 'Alan dışı',
  'GEO_LOW_ACCURACY': 'Konum belirsiz',
  'GEO_UNAVAILABLE': 'Konum yok',
  'CAMERA_REUSED': 'Kamera tekrarı',
  'DEVICE_SHARED': 'Cihaz paylaşımı',
};

/// Dashboard explanations, verbatim from docs/legacy-yoklama/07-DECISION-ENGINE.md §3.
const flagDescriptions = <String, String>{
  'LATENCY_HIGH': 'Optik gecikme eşiğin üzerinde (olası canlı aktarım)',
  'SCREEN_SUSPECT': 'QR karede çok büyük (olası ekrandan okuma)',
  'NO_FRAME': 'Kamera karesi yüklenmedi',
  'NO_SELFIE': 'Ön kamera fotoğrafı alınamadı',
  'CLOCK_POOR': 'Saat senkronu zayıf, gecikme ölçümü güvenilmez',
  'CLOCK_INCONSISTENT': 'Saat tutarsız',
  'GEO_OUTSIDE': 'Derslik alanı dışında',
  'GEO_LOW_ACCURACY': 'Konum doğruluğu düşük',
  'GEO_UNAVAILABLE': 'Konum alınamadı',
  'CAMERA_REUSED': 'Aynı kamera başka öğrencide kullanılmış',
  'DEVICE_SHARED': 'Bu cihazdan başka bir öğrenci numarasıyla da yoklama denenmiş',
};

String flagLabel(String f) => flagLabels[f] ?? f;
String flagDescription(String f) => flagDescriptions[f] ?? '';

const roleLabels = <String, String>{'OWNER': 'Sahip', 'INSTRUCTOR': 'Öğretim elemanı', 'ASSISTANT': 'Asistan', 'STUDENT': 'Öğrenci'};
String roleLabel(String? role) => roleLabels[role] ?? (role ?? '');

const sessionStatusLabels = <String, String>{'DRAFT': 'Taslak', 'OPEN': 'Açık', 'CLOSED': 'Kapandı'};
String sessionStatusLabel(String s) => sessionStatusLabels[s] ?? s;
Tone sessionStatusTone(String s) => switch (s) { 'OPEN' => Tone.success, 'CLOSED' => Tone.warning, _ => Tone.info };

Tone rateTone(double? rate) => switch (rateLevel(rate)) { 'danger' => Tone.danger, 'warning' => Tone.warning, 'success' => Tone.success, _ => Tone.neutral };

/// Lower-case for Turkish text ("İ" → "i", "I" → "ı"), used by the search boxes.
String trLower(String s) => s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

/// A date-only value ("2026-10-01") as "1 Eki 2026"; '—' when absent.
String fmtDay(String? isoDate) {
  if (isoDate == null || isoDate.isEmpty) return '—';
  final d = DateTime.tryParse(isoDate);
  return d == null ? isoDate : fmtDate(d);
}

/// Flag badge with its explanation as a tooltip.
class FlagPill extends StatelessWidget {
  const FlagPill(this.flag, {super.key});
  final String flag;
  @override
  Widget build(BuildContext context) {
    final desc = flagDescription(flag);
    final pill = Pill(flagLabel(flag), tone: Tone.warning);
    return desc.isEmpty ? pill : Tooltip(message: desc, child: pill);
  }
}

/// Success bar with the percentage next to it.
class RateBar extends StatelessWidget {
  const RateBar(this.rate, {super.key, this.width = 90});
  final double? rate;
  final double width;
  @override
  Widget build(BuildContext context) {
    final tone = rateTone(rate);
    final fg = tone == Tone.neutral ? context.sis.muted : toneColors(context, tone).$1;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: width,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(value: rate == null || rate!.isNaN ? 0 : rate!.clamp(0, 1).toDouble(), minHeight: 8, color: fg, backgroundColor: context.sis.line),
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(width: 44, child: Text(fmtPercent(rate), style: mono(context, size: 13, weight: FontWeight.w600, color: tone == Tone.neutral ? context.sis.ink : fg))),
    ]);
  }
}

/// Inline error of a form or dialog.
class FormError extends StatelessWidget {
  const FormError(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => message.isEmpty
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(message, tone: Tone.danger));
}

/// Horizontally scrollable table inside a card, for the wide layout of dense lists.
class TableCard extends StatelessWidget {
  const TableCard({super.key, required this.columns, required this.rows, this.minWidth = 560});
  final List<String> columns;
  final List<List<Widget>> rows;
  final double minWidth;
  @override
  Widget build(BuildContext context) => Card(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth < minWidth ? minWidth : box.maxWidth),
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder(horizontalInside: BorderSide(color: context.sis.line)),
                children: [
                  TableRow(children: [for (final c in columns) Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 10), child: Text(c.toUpperCase(), style: context.text.labelSmall))]),
                  for (final r in rows)
                    TableRow(children: [
                      for (final cell in r) Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: DefaultTextStyle.merge(style: context.text.bodyMedium, child: cell)),
                    ]),
                ],
              ),
            ),
          ),
        ),
      );
}
