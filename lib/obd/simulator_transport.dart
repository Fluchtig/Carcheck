import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'transport.dart';

/// A fake ELM327 on a CAN car, so the app can be tried without hardware.
/// The engine idles, then revs up and down; a few trouble codes are stored.
class SimulatorTransport implements ObdTransport {
  SimulatorTransport({this.responseDelay = const Duration(milliseconds: 40)});

  final Duration responseDelay;
  final _controller = StreamController<Uint8List>();
  final _start = DateTime.now();
  final _rand = Random(7);
  final _rx = StringBuffer();
  bool _echo = true;
  bool _codesCleared = false;

  @override
  String get name => 'شبیه‌ساز';

  @override
  Stream<Uint8List> get input => _controller.stream;

  @override
  Future<void> write(Uint8List data) async {
    _rx.write(latin1.decode(data));
    var text = _rx.toString();
    while (text.contains('\r')) {
      final i = text.indexOf('\r');
      final cmd = text.substring(0, i).trim().toUpperCase().replaceAll(' ', '');
      text = text.substring(i + 1);
      final reply = _respond(cmd);
      final out = '${_echo ? '$cmd\r' : ''}$reply\r\r>';
      Future<void>.delayed(responseDelay, () {
        if (!_controller.isClosed) {
          _controller.add(Uint8List.fromList(latin1.encode(out)));
        }
      });
    }
    _rx
      ..clear()
      ..write(text);
  }

  double get _t => DateTime.now().difference(_start).inMilliseconds / 1000;

  String _hex(int v, [int bytes = 1]) {
    final s = v
        .clamp(0, (1 << (8 * bytes)) - 1)
        .toRadixString(16)
        .padLeft(bytes * 2, '0')
        .toUpperCase();
    return [for (var i = 0; i < s.length; i += 2) s.substring(i, i + 2)]
        .join(' ');
  }

  String _respond(String cmd) {
    if (cmd == 'ATZ') {
      _echo = true;
      return '\r\rELM327 v1.5';
    }
    if (cmd == 'ATE0') {
      _echo = false;
      return 'OK';
    }
    if (cmd == 'ATRV') {
      return '${(13.9 + _rand.nextDouble() * 0.3).toStringAsFixed(1)}V';
    }
    if (cmd == 'ATDPN') return 'A6';
    if (cmd == 'ATDP') return 'AUTO, ISO 15765-4 (CAN 11/500)';
    if (cmd == 'ATI') return 'ELM327 v1.5';
    if (cmd.startsWith('AT')) return 'OK';

    // Engine cycle: 20 s period between idle (800) and 3500 rpm.
    final phase = (sin(_t * 2 * pi / 20) + 1) / 2;
    final rpm = 800 + phase * 2700 + _rand.nextDouble() * 40;
    final speed = phase * 90;
    final coolant = min(90.0, 40 + _t * 2);

    switch (cmd) {
      case '0100':
        return '41 00 BE 3F B8 13';
      case '0120':
        return '41 20 80 07 E0 11';
      case '0140':
        return '41 40 44 CC 00 21';
      case '0160':
        return 'NO DATA';
      case '0101':
        return _codesCleared ? '41 01 00 07 E5 00' : '41 01 82 07 E5 00';
      case '0104':
        return '41 04 ${_hex((20 + phase * 60) * 255 ~/ 100)}';
      case '0105':
        return '41 05 ${_hex(coolant.round() + 40)}';
      case '0106':
        return '41 06 ${_hex(128 + _rand.nextInt(10) - 5)}';
      case '0107':
        return '41 07 ${_hex(133)}';
      case '010B':
        return '41 0B ${_hex((30 + phase * 60).round())}';
      case '010C':
        return '41 0C ${_hex((rpm * 4).round(), 2)}';
      case '010D':
        return '41 0D ${_hex(speed.round())}';
      case '010E':
        return '41 0E ${_hex(((10 + phase * 20) + 64) * 2 ~/ 1)}';
      case '010F':
        return '41 0F ${_hex(65)}';
      case '0110':
        return '41 10 ${_hex(((3 + phase * 40) * 100).round(), 2)}';
      case '0111':
        return '41 11 ${_hex((15 + phase * 60) * 255 ~/ 100)}';
      case '0114':
        final v = 0.1 + _rand.nextDouble() * 0.8;
        return '41 14 ${_hex((v * 200).round())} 80';
      case '0115':
        return '41 15 ${_hex(140)} FF';
      case '011F':
        return '41 1F ${_hex(_t.round(), 2)}';
      case '0121':
        return _codesCleared ? '41 21 00 00' : '41 21 00 2A';
      case '012F':
        return '41 2F ${_hex(160)}';
      case '0133':
        return '41 33 ${_hex(87)}';
      case '0142':
        return '41 42 ${_hex(14100 + _rand.nextInt(200), 2)}';
      case '0146':
        return '41 46 ${_hex(62)}';
      case '015C':
        return '41 5C ${_hex(min(105, 40 + _t * 1.5).round() + 40)}';
      case '03':
        // Two stored codes: P0301 and P0420.
        return _codesCleared ? '43 00' : '43 02 03 01 04 20';
      case '07':
        return _codesCleared ? '47 00' : '47 01 01 71';
      case '0A':
        return '4A 00';
      case '04':
        _codesCleared = true;
        return '44';
      case '0902':
        return '014\r0: 49 02 01 57 56 57\r1: 5A 5A 5A 31 4B 5A 41\r2: 4D 30 30 30 30 30 31';
    }
    return 'NO DATA';
  }

  @override
  Future<void> close() async {
    await _controller.close();
  }
}
