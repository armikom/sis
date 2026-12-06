import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'common.dart';

/// `/t/sessions/new?courseId=` — a new attendance session, optionally opened right away.
class SessionCreatePage extends StatefulWidget {
  const SessionCreatePage({super.key, this.courseId});

  /// Course preselected by the link (the course page's "Yeni oturum").
  final int? courseId;
  @override
  State<SessionCreatePage> createState() => _SessionCreatePageState();
}

class _SessionCreatePageState extends State<SessionCreatePage> {
  List<Json>? _courses;
  List<Json> _classrooms = const [];
  Object? _loadError;
  String _error = '';
  bool _saving = false;

  int? _courseId, _classroomId;
  // A sensible default title: today's date (the teacher usually edits it to "Hafta N"). Display text only.
  final _title = TextEditingController(text: DateFormat('d MMMM yyyy', 'tr_TR').format(DateTime.now()));
  final _duration = TextEditingController(text: '10');
  final _refreshMs = TextEditingController(text: '1000');
  final _requiredScans = TextEditingController(text: '3');
  String _geoMode = 'OFF', _bleMode = 'OFF';
  bool _frameCapture = true;
  bool _selfieCapture = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_title, _duration, _refreshMs, _requiredScans]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final [c, cl] = await Future.wait([api.getList('/api/courses'), api.getList('/api/classrooms')]);
      if (!mounted) return;
      // Sessions can only be created by the staff of a course.
      final courses = asJsonList(c).where((x) => x.flag('staff', true)).toList();
      setState(() {
        _courses = courses;
        _classrooms = asJsonList(cl);
        _courseId = courses.any((x) => x.integer('id') == widget.courseId) ? widget.courseId : (courses.isEmpty ? null : courses.first.integer('id'));
        _loadError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  Json? get _classroom {
    for (final c in _classrooms) {
      if (c.integer('id') == _classroomId) return c;
    }
    return null;
  }

  /// Same requirement as the server: coordinates and a radius.
  bool get _hasGeo {
    final c = _classroom;
    return c != null && c.numOrNull('latitude') != null && c.numOrNull('longitude') != null && c.intOrNull('radiusM') != null;
  }

  bool get _hasBle => _classroom?.flag('hasBleKey') ?? false;

  /// Geo/BLE checks need the classroom to support them; fall back to OFF instead of a server error.
  void _onClassroom(int? id) => setState(() {
        _classroomId = id;
        if (_geoMode == 'FLAG' && !_hasGeo) _geoMode = 'OFF';
        if (_bleMode == 'OPTIONAL' && !_hasBle) _bleMode = 'OFF';
      });

  Future<void> _create({required bool open}) async {
    final courseId = _courseId;
    final title = _title.text.trim();
    final duration = int.tryParse(_duration.text.trim()), refresh = int.tryParse(_refreshMs.text.trim()), scans = int.tryParse(_requiredScans.text.trim());
    String? problem;
    if (courseId == null) {
      problem = 'Bir ders seçin.';
    } else if (title.isEmpty) {
      problem = 'Başlık gerekli.';
    } else if (duration == null || duration < 1 || duration > 240) {
      problem = 'Süre 1–240 dakika arasında olmalı.';
    } else if (refresh == null || refresh < 500 || refresh > 5000) {
      problem = 'QR yenileme 500–5000 ms arasında olmalı.';
    } else if (scans == null || scans < 2 || scans > 6) {
      problem = 'Gerekli tarama 2–6 arasında olmalı.';
    }
    if (problem != null) {
      setState(() => _error = problem!);
      return;
    }
    setState(() {
      _error = '';
      _saving = true;
    });
    try {
      final s = Map<String, dynamic>.from(await api.post('/api/sessions', {
        'courseId': courseId,
        'title': title,
        'durationMinutes': duration,
        'refreshMs': refresh,
        'requiredScans': scans,
        'geoMode': _geoMode,
        'bleMode': _bleMode,
        'frameCapture': _frameCapture,
        'selfieCapture': _selfieCapture,
        'classroomId': ?_classroomId,
      }) as Map);
      // The session exists now; if opening fails the dashboard still offers "Başlat".
      if (open) {
        try {
          await api.post('/api/sessions/${s.integer('id')}/open');
        } catch (_) {}
      }
      if (mounted) context.pushReplacement('/t/sessions/${s.integer('id')}');
    } catch (e) {
      // e.g. geoMode=FLAG without classroom coordinates; the server's details name the field.
      final extra = e is ApiException ? e.details.values.join(' ') : '';
      if (mounted) setState(() => _error = '${errorText(e)} $extra'.trim());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final courses = _courses;
    final back = widget.courseId != null ? '/t/courses/${widget.courseId}' : '/t';
    if (courses == null) {
      return PageScaffold(
        title: 'Yeni oturum',
        backTo: back,
        child: _loadError == null
            ? const LoadingView()
            : ErrorView(
                message: errorText(_loadError!),
                onRetry: () {
                  setState(() => _loadError = null);
                  _load();
                }),
      );
    }
    if (courses.isEmpty) {
      return PageScaffold(title: 'Yeni oturum', backTo: back, child: const EmptyView(message: 'Oturum açabileceğiniz bir ders yok.', icon: Icons.class_outlined));
    }
    return PageScaffold(
      title: 'Yeni oturum',
      backTo: back,
      maxWidth: 600,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<int>(
              initialValue: _courseId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Ders'),
              items: [for (final c in courses) DropdownMenuItem(value: c.integer('id'), child: Text('${c.str('code')} — ${c.str('name')}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _courseId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _classroomId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Derslik'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('— Yok —')),
                for (final c in _classrooms) DropdownMenuItem<int?>(value: c.integer('id'), child: Text(c.str('name'), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _onClassroom,
            ),
            const SizedBox(height: 12),
            TextField(controller: _title, maxLength: 200, decoration: const InputDecoration(labelText: 'Başlık', counterText: '')),
            const SizedBox(height: 12),
            TextField(controller: _duration, keyboardType: TextInputType.number, style: mono(context), decoration: const InputDecoration(labelText: 'Süre (dk)')),
          ]),
        ),
        const SizedBox(height: 12),
        Card(
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              title: Text('Gelişmiş ayarlar', style: context.text.titleSmall),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AutoGrid(minItemWidth: 200, gap: 12, children: [
                  TextField(controller: _refreshMs, keyboardType: TextInputType.number, style: mono(context), decoration: const InputDecoration(labelText: 'QR yenileme (ms)', helperText: '500–5000')),
                  TextField(controller: _requiredScans, keyboardType: TextInputType.number, style: mono(context), decoration: const InputDecoration(labelText: 'Gerekli tarama', helperText: '2–6')),
                ]),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('geo-$_geoMode-$_hasGeo'),
                  initialValue: _geoMode,
                  decoration: InputDecoration(labelText: 'Konum modu', helperText: _hasGeo ? null : 'Konum için koordinatları tanımlı bir derslik seçin.'),
                  items: [
                    const DropdownMenuItem(value: 'OFF', child: Text('Kapalı')),
                    DropdownMenuItem(value: 'FLAG', enabled: _hasGeo, child: Text('İşaretle', style: _hasGeo ? null : TextStyle(color: context.sis.muted))),
                  ],
                  onChanged: (v) => setState(() => _geoMode = v ?? 'OFF'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('ble-$_bleMode-$_hasBle'),
                  initialValue: _bleMode,
                  decoration: InputDecoration(labelText: 'BLE modu', helperText: _hasBle ? null : 'BLE için anahtarı üretilmiş bir derslik seçin.'),
                  items: [
                    const DropdownMenuItem(value: 'OFF', child: Text('Kapalı')),
                    DropdownMenuItem(value: 'OPTIONAL', enabled: _hasBle, child: Text('İsteğe bağlı', style: _hasBle ? null : TextStyle(color: context.sis.muted))),
                  ],
                  onChanged: (v) => setState(() => _bleMode = v ?? 'OFF'),
                ),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Kare yakalama'), value: _frameCapture, onChanged: (v) => setState(() => _frameCapture = v)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Selfie (ön kamera fotoğrafı)'),
                  subtitle: const Text('Yoklama tamamlanmadan hemen önce ön kameradan öğrencinin fotoğrafı çekilir.'),
                  value: _selfieCapture,
                  onChanged: (v) => setState(() => _selfieCapture = v),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        FormError(_error),
        Wrap(spacing: 10, runSpacing: 10, children: [
          FilledButton(onPressed: _saving ? null : () => unawaited(_create(open: false)), child: const Text('Yeni oturum')),
          OutlinedButton.icon(
            onPressed: _saving ? null : () => unawaited(_create(open: true)),
            icon: const Icon(Icons.play_arrow, size: 18),
            label: const Text('Oluştur ve başlat'),
          ),
          if (_saving) const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
        ]),
      ]),
    );
  }
}
