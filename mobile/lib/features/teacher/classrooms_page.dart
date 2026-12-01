import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'common.dart';

/// `/t/classrooms` — classrooms with their location (for the geo check) and BLE beacon.
class ClassroomsPage extends StatefulWidget {
  const ClassroomsPage({super.key});
  @override
  State<ClassroomsPage> createState() => _ClassroomsPageState();
}

class _ClassroomsPageState extends State<ClassroomsPage> {
  final _view = GlobalKey<AsyncViewState<List<Json>>>();

  /// The key of the last "generate" call; the server never shows it again.
  Json? _bleKey;
  String _error = '';

  Future<void> _edit([Json? classroom]) async {
    final saved = await showAdaptiveSheet<bool>(context, title: classroom == null ? 'Yeni derslik' : 'Dersliği düzenle', builder: (_) => _ClassroomForm(classroom: classroom));
    if (saved == true) await _view.currentState?.reload();
  }

  Future<void> _run(Future<void> Function() fn) async {
    setState(() => _error = '');
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _delete(Json c) async {
    if (!await confirmDialog(context, title: 'Dersliği sil', message: '"${c.str('name')}" dersliği silinsin mi?', confirmLabel: 'Sil', danger: true)) return;
    await _run(() async {
      await api.delete('/api/classrooms/${c.integer('id')}');
      await _view.currentState?.reload();
    });
  }

  Future<void> _generateBle(Json c) async {
    if (c.flag('hasBleKey') &&
        !await confirmDialog(context, title: 'Yeni BLE anahtarı', message: 'Yeni anahtar üretilirse beacon firmware\'i yeniden yüklenmelidir. Devam edilsin mi?', confirmLabel: 'Üret')) {
      return;
    }
    await _run(() async {
      final r = await api.post('/api/classrooms/${c.integer('id')}/ble-key');
      if (mounted) setState(() => _bleKey = Map<String, dynamic>.from(r as Map));
      await _view.currentState?.reload();
    });
  }

  /// Lines for firmware/ble-beacon/secrets.h (docs/legacy-yoklama/08 §3.1).
  static String _secretsH(Json k) => '#pragma once\n#define BEACON_NAME "YKL-${k.strOrNull('beaconId') ?? 'XXX'}"\n#define BLE_KEY_HEX "${k.str('keyHex')}"';

  @override
  Widget build(BuildContext context) {
    final key = _bleKey;
    return PageScaffold(
      title: 'Derslikler',
      onRefresh: () async => _view.currentState?.reload(),
      actions: [
        if (context.isCompact)
          IconButton(tooltip: 'Yeni derslik', icon: const Icon(Icons.add), onPressed: _edit)
        else
          FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.add, size: 18), label: const Text('Yeni derslik')),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormError(_error),
        if (key != null) ...[
          Card(
            color: context.sis.warningSoft,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: context.sis.warning)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(Icons.key, size: 18, color: context.sis.warning),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Bu anahtar yalnızca bir kez gösterilir!', style: context.text.titleSmall)),
                ]),
                const SizedBox(height: 10),
                SelectableText(key.str('keyHex'), style: mono(context, size: 13.5)),
                const SizedBox(height: 12),
                Text('firmware/ble-beacon/secrets.h:', style: context.text.bodySmall),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: context.sis.surface, borderRadius: BorderRadius.circular(8)),
                  child: SelectableText(_secretsH(key), style: mono(context, size: 12.5)),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton(onPressed: () => copyToClipboard(context, key.str('keyHex')), child: const Text('Anahtarı kopyala')),
                  OutlinedButton(onPressed: () => copyToClipboard(context, _secretsH(key)), child: const Text('secrets.h kopyala')),
                  TextButton(onPressed: () => setState(() => _bleKey = null), child: const Text('Kapat')),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 14),
        ],
        AsyncView<List<Json>>(
          key: _view,
          load: () async => asJsonList(await api.getList('/api/classrooms')),
          builder: (context, rooms, reload) {
            if (rooms.isEmpty) {
              return EmptyView(message: 'Henüz derslik eklenmedi.', icon: Icons.meeting_room_outlined, action: FilledButton(onPressed: _edit, child: const Text('Yeni derslik')));
            }
            return ListCard(children: [for (final c in rooms) _row(c)]);
          },
        ),
      ]),
    );
  }

  Widget _row(Json c) {
    final lat = c.numOrNull('latitude'), lng = c.numOrNull('longitude'), radius = c.intOrNull('radiusM');
    final beacon = c.str('bleBeaconId');
    return RowTile(
      leading: Icon(Icons.meeting_room_outlined, color: context.sis.muted),
      title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(c.str('name')),
        if (c.flag('hasBleKey')) const Pill('BLE', tone: Tone.success, icon: Icons.bluetooth),
      ]),
      subtitle: Text(
        [
          if (lat != null && lng != null) '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}${radius != null ? ' · $radius m' : ''}' else 'Konum tanımlı değil',
          if (beacon.isNotEmpty) 'YKL-$beacon',
        ].join(' · '),
        style: mono(context, size: 12.5, color: context.sis.muted),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'İşlemler',
        onSelected: (v) => switch (v) { 'edit' => _edit(c), 'ble' => _generateBle(c), _ => _delete(c) },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'edit', child: Text('Düzenle')),
          PopupMenuItem(value: 'ble', child: Text('BLE anahtarı üret')),
          PopupMenuItem(value: 'delete', child: Text('Sil')),
        ],
      ),
      onTap: () => _edit(c),
    );
  }
}

class _ClassroomForm extends StatefulWidget {
  const _ClassroomForm({this.classroom});
  final Json? classroom;
  @override
  State<_ClassroomForm> createState() => _ClassroomFormState();
}

class _ClassroomFormState extends State<_ClassroomForm> {
  late final _name = TextEditingController(text: widget.classroom?.str('name') ?? '');
  late final _lat = TextEditingController(text: _numText(widget.classroom?.numOrNull('latitude')));
  late final _lng = TextEditingController(text: _numText(widget.classroom?.numOrNull('longitude')));
  late final _radius = TextEditingController(text: widget.classroom?.intOrNull('radiusM')?.toString() ?? '');
  late final _ble = TextEditingController(text: widget.classroom?.str('bleBeaconId') ?? '');
  String _error = '';
  bool _locating = false;

  static String _numText(double? v) => v == null ? '' : v.toString();
  static double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    for (final c in [_name, _lat, _lng, _radius, _ble]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _useMyLocation() async {
    setState(() {
      _error = '';
      _locating = true;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw const LocationServiceDisabledException();
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw const PermissionDeniedException('denied');
      }
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
      if (!mounted) return;
      setState(() {
        _lat.text = p.latitude.toStringAsFixed(6);
        _lng.text = p.longitude.toStringAsFixed(6);
        if (_radius.text.trim().isEmpty) _radius.text = '50';
      });
    } on LocationServiceDisabledException {
      if (mounted) setState(() => _error = 'Konum servisi kapalı. Cihazın konumunu açıp tekrar deneyin.');
    } on PermissionDeniedException {
      if (mounted) setState(() => _error = 'Konum izni verilmedi.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Konum alınamadı.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim(), ble = _ble.text.trim();
    final lat = _parse(_lat.text), lng = _parse(_lng.text);
    final radius = int.tryParse(_radius.text.trim());
    String? problem;
    if (name.isEmpty) {
      problem = 'Derslik adı gerekli.';
    } else if ((_lat.text.trim().isNotEmpty && lat == null) || (_lng.text.trim().isNotEmpty && lng == null)) {
      problem = 'Enlem ve boylam sayı olmalı.';
    } else if (_radius.text.trim().isNotEmpty && radius == null) {
      problem = 'Yarıçap tam sayı olmalı (metre).';
    } else if (!RegExp(r'^[A-Za-z0-9_-]*$').hasMatch(ble)) {
      problem = 'BLE Beacon ID yalnızca harf, rakam, "_" ve "-" içerebilir.';
    }
    if (problem != null) {
      setState(() => _error = problem!);
      return;
    }
    setState(() => _error = '');
    // Empty fields are left out, as in the web client.
    final body = <String, dynamic>{'name': name, 'latitude': ?lat, 'longitude': ?lng, 'radiusM': ?radius, if (ble.isNotEmpty) 'bleBeaconId': ble};
    try {
      final id = widget.classroom?.integer('id');
      if (id != null) {
        await api.put('/api/classrooms/$id', body);
      } else {
        await api.post('/api/classrooms', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    const decimal = TextInputType.numberWithOptions(decimal: true, signed: true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: _name, autofocus: widget.classroom == null, maxLength: 100, decoration: const InputDecoration(labelText: 'Derslik adı', counterText: '')),
      const SizedBox(height: 12),
      AutoGrid(minItemWidth: 110, gap: 10, children: [
        TextField(controller: _lat, keyboardType: decimal, style: mono(context), decoration: const InputDecoration(labelText: 'Enlem')),
        TextField(controller: _lng, keyboardType: decimal, style: mono(context), decoration: const InputDecoration(labelText: 'Boylam')),
        TextField(controller: _radius, keyboardType: TextInputType.number, style: mono(context), decoration: const InputDecoration(labelText: 'Yarıçap (m)')),
      ]),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _locating ? null : _useMyLocation,
          icon: _locating ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location, size: 18),
          label: Text(_locating ? 'Konum alınıyor…' : 'Konumumu kullan'),
        ),
      ),
      const SizedBox(height: 12),
      TextField(controller: _ble, maxLength: 16, autocorrect: false, style: mono(context), decoration: const InputDecoration(labelText: 'BLE Beacon ID', counterText: '', helperText: 'Beacon adı: YKL-<ID>')),
      const SizedBox(height: 16),
      FormError(_error),
      BusyButton(onPressed: _save, label: 'Kaydet', expand: true),
    ]);
  }
}
