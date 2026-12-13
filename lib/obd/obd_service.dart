import 'dart:async';
import 'dart:convert';

import 'dtc.dart';
import 'elm327.dart';
import 'pids.dart';
import 'transport.dart';

/// High level diagnostics on top of the ELM327 driver.
class ObdService {
  ObdService(ObdTransport transport) : elm = Elm327(transport);

  final Elm327 elm;
  Set<int> supportedPids = {};
  String? protocol;

  String get adapterName => elm.transport.name;

  Future<void> connect() async {
    protocol = await elm.initialize();
    supportedPids = await _readSupportedPids();
  }

  Future<Set<int>> _readSupportedPids() async {
    final result = <int>{};
    for (var base = 0x00; base <= 0xA0; base += 0x20) {
      // Only ask the next range if the previous one says it exists.
      if (base != 0 && !result.contains(base)) break;
      final hex = base.toRadixString(16).padLeft(2, '0').toUpperCase();
      List<List<int>> msgs;
      try {
        msgs = await elm.request('01$hex');
      } on ElmException {
        break;
      }
      for (final m in msgs) {
        result.addAll(parseSupported(base, m));
      }
    }
    return result;
  }

  /// PIDs from [livePids] the car says it supports. If the car reported
  /// nothing (some clones), all of them are returned.
  List<Pid> get availablePids {
    if (supportedPids.isEmpty) return livePids;
    return livePids.where((p) => supportedPids.contains(p.code)).toList();
  }

  Future<double?> readPid(Pid pid) async {
    final msgs = await elm.request(pid.command);
    for (final m in msgs) {
      final v = decodePid(pid, m);
      if (v != null) return v;
    }
    return null;
  }

  Future<MonitorStatus?> readStatus() async {
    final msgs = await elm.request('0101');
    for (final m in msgs) {
      final s = MonitorStatus.parse(m);
      if (s != null) return s;
    }
    return null;
  }

  Future<List<Dtc>> readDtcs() async {
    final result = <Dtc>[];
    Future<void> read(String mode, int response, DtcKind kind) async {
      try {
        final msgs = await elm.request(
          mode,
          timeout: const Duration(seconds: 8),
        );
        result.addAll(
          parseDtcMessages(msgs, response, isCan: elm.isCan, kind: kind),
        );
      } on ElmException {
        // Mode 0A (permanent) is not supported by older cars.
      }
    }

    await read('03', 0x43, DtcKind.stored);
    await read('07', 0x47, DtcKind.pending);
    await read('0A', 0x4A, DtcKind.permanent);
    return result;
  }

  /// Mode 04: clears stored codes and freeze frame, turns off the check
  /// engine lamp and resets readiness monitors.
  Future<bool> clearDtcs() async {
    final lines = await elm.send('04', timeout: const Duration(seconds: 10));
    return lines.any((l) => l.replaceAll(' ', '').startsWith('44'));
  }

  /// Mode 09 PID 02: Vehicle Identification Number.
  Future<String?> readVin() async {
    final msgs = await elm.request('0902', timeout: const Duration(seconds: 8));
    // Older protocols send the VIN in several numbered messages; CAN sends
    // one long message. Both start with 49 02 and a counter byte.
    final chars = <int>[];
    for (final m in msgs) {
      if (m.length < 3 || m[0] != 0x49 || m[1] != 0x02) continue;
      chars.addAll(m.sublist(3).where((b) => b >= 0x30 && b <= 0x5A));
    }
    final vin = latin1.decode(chars);
    if (vin.length >= 17) return vin.substring(vin.length - 17);
    if (vin.isNotEmpty) return vin;
    return null;
  }

  Future<void> disconnect() => elm.close();
}
