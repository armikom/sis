import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import 'theme.dart';

export '../core/api.dart' show errorText, ApiException;
export 'theme.dart';

/* ---------- formatting ---------- */

final _dDate = DateFormat('d MMM yyyy', 'tr_TR');
final _dDateTime = DateFormat('d MMM yyyy HH:mm', 'tr_TR');
final _dTime = DateFormat('HH:mm', 'tr_TR');

String fmtDate(DateTime? d) => d == null ? '—' : _dDate.format(d);
String fmtDateTime(DateTime? d) => d == null ? '—' : _dDateTime.format(d);
String fmtTime(DateTime? d) => d == null ? '—' : _dTime.format(d);

/// "12", "12,5" — at most [digits] decimals, Turkish decimal comma, no trailing zeros.
String fmtNum(num? v, {int digits = 2}) {
  if (v == null) return '—';
  var s = v.toStringAsFixed(digits);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return s.replaceAll('.', ',');
}

/// 0..1 → "%73".
String fmtPercent(num? share) => share == null ? '—' : '%${(share * 100).round()}';

/* ---------- page frame ---------- */

/// Frame of every screen: title bar with a back arrow and the content centred at a readable width.
///
/// [backTo]: where the back arrow leads when there is nothing to pop (deep link / page reload on the web).
/// Give either [child] (wrapped in a scroll view with padding) or [body] (you handle scrolling yourself).
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.backTo,
    this.actions,
    this.child,
    this.body,
    this.bottom,
    this.floatingActionButton,
    this.maxWidth = 960,
    this.onRefresh,
  }) : assert(child != null || body != null);

  final String title;
  final String? subtitle;
  final String? backTo;
  final List<Widget>? actions;
  final Widget? child;
  final Widget? body;
  final PreferredSizeWidget? bottom;
  final Widget? floatingActionButton;
  final double maxWidth;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final canPop = context.canPop();
    Widget content = body ??
        SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(context.isCompact ? 16 : 24, 8, context.isCompact ? 16 : 24, 40),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
          ),
        );
    if (onRefresh != null && body == null) content = RefreshIndicator(onRefresh: onRefresh!, child: content);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: canPop || backTo != null
            ? IconButton(
                tooltip: 'Geri',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => canPop ? context.pop() : context.go(backTo!),
              )
            : null,
        titleSpacing: canPop || backTo != null ? 0 : (context.isCompact ? 16 : 24),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [...?actions, const SizedBox(width: 8)],
        bottom: bottom,
      ),
      floatingActionButton: floatingActionButton,
      body: SafeArea(top: false, child: content),
    );
  }
}

/* ---------- async loading ---------- */

/// Loads data once, shows a spinner / an error with "retry", then [builder].
/// Reload from outside with a `GlobalKey<AsyncViewState<T>>` and `key.currentState?.reload()`,
/// or from inside the builder with the `reload` callback (keeps the old data on screen while loading).
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder, this.loading});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  final Widget? loading;

  @override
  State<AsyncView<T>> createState() => AsyncViewState<T>();
}

class AsyncViewState<T> extends State<AsyncView<T>> {
  T? _data;
  bool _has = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _has = true;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_has) return widget.builder(context, _data as T, reload);
    if (_error != null) {
      return ErrorView(
          message: errorText(_error!),
          onRetry: () {
            setState(() => _error = null);
            reload();
          });
    }
    return widget.loading ?? const LoadingView();
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) =>
      const Padding(padding: EdgeInsets.all(48), child: Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5))));
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.error_outline, color: context.sis.danger, size: 32),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: context.text.bodyLarge),
            if (onRetry != null) ...[const SizedBox(height: 16), OutlinedButton(onPressed: onRetry, child: const Text('Tekrar dene'))],
          ]),
        ),
      );
}

/// "Nothing here yet" placeholder with an optional action.
class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.message, this.icon = Icons.inbox_outlined, this.action});
  final String message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: context.sis.muted, size: 30),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center, style: context.text.bodyMedium!.copyWith(color: context.sis.muted)),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ]),
        ),
      );
}

/* ---------- building blocks ---------- */

/// Bordered card with an optional heading row.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, this.subtitle, this.trailing, required this.child, this.padding = const EdgeInsets.all(16)});
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 0),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title!, style: context.text.titleMedium),
                    if (subtitle != null) Text(subtitle!, style: context.text.bodySmall),
                  ]),
                ),
                ?trailing,
              ]),
            ),
          Padding(padding: padding, child: child),
        ]),
      );
}

/// Small uppercase label above a group of things.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 20, bottom: 8), child: Text(text.toUpperCase(), style: context.text.labelSmall));
}

enum Tone { neutral, info, success, warning, danger, purple }

(Color fg, Color bg) toneColors(BuildContext context, Tone tone) {
  final c = context.sis;
  return switch (tone) {
    Tone.neutral => (c.muted, c.paper),
    Tone.info => (c.primary, c.primarySoft),
    Tone.success => (c.success, c.successSoft),
    Tone.warning => (c.warning, c.warningSoft),
    Tone.danger => (c.danger, c.dangerSoft),
    Tone.purple => (c.purple, c.purpleSoft),
  };
}

/// Status badge: "Açık", "İnceleme", "Yayında"…
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.tone = Tone.neutral, this.icon});
  final String label;
  final Tone tone;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6), border: tone == Tone.neutral ? Border.all(color: context.sis.line) : null),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
        Flexible(child: Text(label, style: context.text.labelMedium!.copyWith(color: fg), overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

/// Coloured notice box (info / warning / error text inside a page).
class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.tone = Tone.info, this.icon, this.action});
  final String message;
  final Tone tone;
  final IconData? icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon ?? (tone == Tone.danger ? Icons.error_outline : tone == Tone.success ? Icons.check_circle_outline : Icons.info_outline), size: 18, color: fg),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: context.text.bodyMedium!.copyWith(color: tone == Tone.neutral ? context.sis.ink : fg))),
        ?action,
      ]),
    );
  }
}

/// A number with a caption: "42 / Katılan".
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.tone = Tone.neutral, this.onTap});
  final String label;
  final String value;
  final Tone tone;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final fg = tone == Tone.neutral ? context.sis.ink : toneColors(context, tone).$1;
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(value, style: mono(context, size: 24, weight: FontWeight.w600, color: fg)),
            const SizedBox(height: 2),
            Text(label, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }
}

/// Lays children out in equal-width columns that wrap: stat tiles, form fields side by side.
class AutoGrid extends StatelessWidget {
  const AutoGrid({super.key, required this.children, this.minItemWidth = 150, this.gap = 10});
  final List<Widget> children;
  final double minItemWidth;
  final double gap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cols = ((box.maxWidth + gap) / (minItemWidth + gap)).floor().clamp(1, children.isEmpty ? 1 : children.length);
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final c in children) SizedBox(width: w, child: c)]);
      });
}

/// Row of a list inside a card: leading, title/subtitle, trailing, chevron when tappable.
class RowTile extends StatelessWidget {
  const RowTile({super.key, required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.dense = false});
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool dense;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 8 : 12),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DefaultTextStyle.merge(style: context.text.titleSmall, child: title),
                if (subtitle != null) ...[const SizedBox(height: 2), DefaultTextStyle.merge(style: context.text.bodySmall, child: subtitle!)],
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            if (onTap != null && trailing == null) Icon(Icons.chevron_right, color: context.sis.muted, size: 20),
          ]),
        ),
      );
}

/// Card whose children are separated by hairlines (lists of [RowTile]).
class ListCard extends StatelessWidget {
  const ListCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(), children[i]],
        ]),
      );
}

/// Filled button that shows a spinner and blocks double taps while [onPressed] runs.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.onPressed, required this.label, this.icon, this.outlined = false, this.danger = false, this.expand = false});
  final Future<void> Function()? onPressed;
  final String label;
  final IconData? icon;
  final bool outlined;
  final bool danger;
  final bool expand;
  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.onPressed == null || _busy ? null : _run;
    final child = Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (_busy)
        const Padding(padding: EdgeInsets.only(right: 10), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
      else if (widget.icon != null)
        Padding(padding: const EdgeInsets.only(right: 8), child: Icon(widget.icon, size: 18)),
      Flexible(child: Text(widget.label, overflow: TextOverflow.ellipsis)),
    ]);
    final danger = context.sis.danger;
    final Widget button = widget.outlined
        ? OutlinedButton(onPressed: onPressed, style: widget.danger ? OutlinedButton.styleFrom(foregroundColor: danger) : null, child: child)
        : FilledButton(onPressed: onPressed, style: widget.danger ? FilledButton.styleFrom(backgroundColor: danger) : null, child: child);
    return widget.expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/* ---------- dialogs & feedback ---------- */

void showToast(BuildContext context, String message, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(message),
    backgroundColor: error ? context.sis.danger : null,
    duration: Duration(seconds: error ? 5 : 3),
  ));
}

/// Runs [action]; on failure shows the server's message as a toast and returns null.
Future<T?> guard<T>(BuildContext context, Future<T> Function() action, {String? success}) async {
  try {
    final r = await action();
    if (success != null && context.mounted) showToast(context, success);
    return r;
  } catch (e) {
    if (context.mounted) showToast(context, errorText(e), error: true);
    return null;
  }
}

Future<bool> confirmDialog(BuildContext context, {required String title, String? message, String confirmLabel = 'Evet', String cancelLabel = 'Vazgeç', bool danger = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(cancelLabel)),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: context.sis.danger) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Asks for one text value; null when cancelled.
Future<String?> promptDialog(BuildContext context,
    {required String title, String? label, String? hint, String initial = '', String confirmLabel = 'Kaydet', int maxLines = 1, bool allowEmpty = false, TextInputType? keyboardType}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: controller,
          autofocus: true,
          maxLines: maxLines,
          keyboardType: keyboardType,
          decoration: InputDecoration(labelText: label, hintText: hint),
          onSubmitted: maxLines == 1 ? (v) => Navigator.pop(context, v.trim()) : null,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: () {
            final v = controller.text.trim();
            if (v.isEmpty && !allowEmpty) return;
            Navigator.pop(context, v);
          },
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}

/// Dialog on wide screens, bottom sheet on phones. [builder] gets a context to pop with a result.
Future<T?> showAdaptiveSheet<T>(BuildContext context, {required String title, required WidgetBuilder builder, double maxWidth = 560}) {
  Widget frame(BuildContext context, {required bool sheet}) => Padding(
        padding: EdgeInsets.fromLTRB(20, sheet ? 0 : 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(title, style: context.text.titleLarge)),
            IconButton(tooltip: 'Kapat', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
          ]),
          const SizedBox(height: 8),
          Flexible(child: SingleChildScrollView(child: builder(context))),
        ]),
      );
  if (context.isCompact) {
    return showModalBottomSheet<T>(context: context, isScrollControlled: true, useSafeArea: true, builder: (c) => frame(c, sheet: true));
  }
  return showDialog<T>(
    context: context,
    builder: (c) => Dialog(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: frame(c, sheet: false))),
  );
}

Future<void> copyToClipboard(BuildContext context, String text, {String message = 'Kopyalandı.'}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showToast(context, message);
}

/// True when [e] is the server's 404 (use to show "not found" instead of a retry box).
bool isNotFound(Object e) => e is ApiException && e.isNotFound;
