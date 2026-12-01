import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import 'clock_sync.dart';

/// Answer of `POST /api/public/checkins/{attemptId}/ble-nonce`.
class BleNonce {
  BleNonce(Json j)
      : nonce = j.str('nonce'),
        expiresInMs = j.integer('expiresInMs', 60000),
        serviceUuid = j.str('serviceUuid'),
        nonceCharUuid = j.str('nonceCharUuid'),
        responseCharUuid = j.str('responseCharUuid'),
        beaconName = j.strOrNull('beaconName');
  final String nonce, serviceUuid, nonceCharUuid, responseCharUuid;
  final int expiresInMs;
  final String? beaconName;
}

/// Classroom beacon challenge-response (02 §10): nonce → beacon → response → server. An optional extra proof of
/// presence: every failure simply means "not verified" and the check-in goes on without it.
class BleProof {
  BleProof(this.attemptId);
  final String attemptId;

  Future<BleNonce>? _nonce;
  double _nonceAt = 0;

  /// Whether this device can talk to a beacon at all (no Bluetooth LE, or a browser without Web Bluetooth: no).
  static Future<bool> available() async {
    try {
      return await FlutterBluePlus.isSupported.timeout(const Duration(seconds: 2));
    } catch (_) {
      return false;
    }
  }

  Future<BleNonce> _fetchNonce() async => BleNonce(Map<String, dynamic>.from(await api.post('/api/public/checkins/$attemptId/ble-nonce') as Map));

  /// Asks for the nonce early so the beacon's name can be shown; errors surface in [verify].
  Future<String?> prefetch() async {
    _nonceAt = MonotonicClock.instance.nowMs();
    final f = _nonce = _fetchNonce();
    try {
      return (await f).beaconName;
    } catch (_) {
      return null;
    }
  }

  /// Runs the exchange. Returns whether the server accepted the beacon's response; never throws.
  Future<bool> verify() async {
    BluetoothDevice? device;
    try {
      var n = await (_nonce ?? _fetchNonce());
      final service = Guid(n.serviceUuid);
      device = await _findBeacon(service, n.beaconName);
      if (device == null) return false;
      await device.connect(timeout: const Duration(seconds: 12), mtu: null);
      // The nonce lives 60 s; if finding the beacon took most of that, get a fresh one.
      if (MonotonicClock.instance.nowMs() - _nonceAt > n.expiresInMs - 10000) n = await _fetchNonce();
      final services = await device.discoverServices();
      final svc = services.firstWhere((s) => s.uuid == Guid(n.serviceUuid));
      final nonceChar = svc.characteristics.firstWhere((c) => c.uuid == Guid(n.nonceCharUuid));
      final responseChar = svc.characteristics.firstWhere((c) => c.uuid == Guid(n.responseCharUuid));
      await nonceChar.write(ascii.encode(n.nonce), withoutResponse: false);
      final response = utf8.decode(await responseChar.read(), allowMalformed: true).trim();
      final r = await api.post('/api/public/checkins/$attemptId/ble', {'response': response});
      return r is Map && r['verified'] == true;
    } catch (_) {
      return false;
    } finally {
      try {
        await device?.disconnect();
      } catch (_) {
        // Already gone.
      }
    }
  }

  /// The beacon advertising the classroom service: the one with the expected name, else the strongest signal.
  /// In the browser the system's device chooser makes the choice.
  Future<BluetoothDevice?> _findBeacon(Guid service, String? name) async {
    final found = <String, ScanResult>{};
    final named = Completer<void>();
    final sub = FlutterBluePlus.onScanResults.listen((results) {
      for (final r in results) {
        found[r.device.remoteId.str] = r;
        final n = r.advertisementData.advName.isNotEmpty ? r.advertisementData.advName : r.device.platformName;
        if (!named.isCompleted && (name == null || n == name)) named.complete();
      }
    }, onError: (Object _) {});
    try {
      await FlutterBluePlus.startScan(withServices: [service], webOptionalServices: [service], timeout: const Duration(seconds: 8));
      // A named match ends the search at once; otherwise listen a little for the strongest beacon.
      await named.future.timeout(const Duration(seconds: 8), onTimeout: () {});
      if (name == null && found.length < 2) await Future<void>.delayed(const Duration(milliseconds: 600));
    } finally {
      await sub.cancel();
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {
        // Scan already over.
      }
    }
    if (found.isEmpty) return null;
    final list = found.values.toList();
    if (name != null) {
      for (final r in list) {
        if (r.advertisementData.advName == name || r.device.platformName == name) return r.device;
      }
    }
    list.sort((a, b) => b.rssi.compareTo(a.rssi));
    return list.first.device;
  }
}
