import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'transport.dart';

/// One line of the raw conversation with the adapter, for the terminal screen.
class LogEntry {
  LogEntry(this.sent, this.text) : time = DateTime.now();
  final bool sent;
  final String text;
  final DateTime time;
}

class ElmException implements Exception {
  ElmException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Talks the ELM327 AT/OBD text protocol over any [ObdTransport].
///
/// Each command is sent with a trailing CR, and the adapter answers with
/// one or more lines followed by the `>` prompt.
class Elm327 {
  Elm327(this.transport) {
    _sub = transport.input.listen(
      _onData,
      onError: (Object e) {
        _pending?.completeError(ElmException('خطای ارتباط: $e'));
        _pending = null;
      },
      onDone: () {
        _closed = true;
        _pending?.completeError(ElmException('ارتباط با آداپتور قطع شد'));
        _pending = null;
      },
    );
  }

  final ObdTransport transport;
  late final StreamSubscription<Uint8List> _sub;
  final StringBuffer _buffer = StringBuffer();
  Completer<String>? _pending;
  Future<void> _queue = Future.value();
  bool _closed = false;

  final _logController = StreamController<LogEntry>.broadcast();
  Stream<LogEntry> get log => _logController.stream;

  /// Adapter firmware string, e.g. "ELM327 v1.5".
  String? version;

  /// Protocol number from ATDPN (1..C). 6..9 are CAN.
  String? protocolNumber;
  String? protocolName;

  bool get isClosed => _closed;
  bool get isCan {
    var p = protocolNumber;
    if (p == null) return false;
    // "A6" means protocol 6 chosen automatically.
    if (p.length == 2 && p.startsWith('A')) p = p.substring(1);
    return ['6', '7', '8', '9', 'B', 'C'].contains(p);
  }

  void _onData(Uint8List data) {
    // Some clones send NUL bytes; drop them.
    _buffer.write(latin1.decode(data.where((b) => b != 0).toList()));
    final text = _buffer.toString();
    final idx = text.indexOf('>');
    if (idx >= 0) {
      final response = text.substring(0, idx);
      _buffer.clear();
      _buffer.write(text.substring(idx + 1));
      final c = _pending;
      _pending = null;
      c?.complete(response);
    }
  }

  /// Sends [command] and returns the cleaned response lines.
  /// Commands are serialized so callers never interleave.
  Future<List<String>> send(
    String command, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    final result = _queue.then((_) => _sendNow(command, timeout));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<List<String>> _sendNow(String command, Duration timeout) async {
    if (_closed) throw ElmException('ارتباط با آداپتور قطع است');
    final completer = Completer<String>();
    _pending = completer;
    _logController.add(LogEntry(true, command));
    await transport.write(Uint8List.fromList(latin1.encode('$command\r')));
    String raw;
    try {
      raw = await completer.future.timeout(timeout);
    } on TimeoutException {
      _pending = null;
      _buffer.clear();
      _logController.add(LogEntry(false, '(بدون پاسخ)'));
      throw ElmException('آداپتور به «$command» پاسخ نداد');
    }
    final lines = raw
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        // Drop the echo if ATE0 has not taken effect yet.
        .where((l) => l.replaceAll(' ', '') != command.replaceAll(' ', ''))
        .where((l) => l != 'SEARCHING...' && l != 'BUS INIT: ...OK')
        .map((l) => l.replaceFirst(RegExp(r'^BUS INIT: \.*(OK)?'), '').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    _logController.add(LogEntry(false, lines.join('\n')));
    return lines;
  }

  /// Resets the adapter and lets it auto-detect the car's protocol.
  /// Returns the protocol description.
  Future<String> initialize() async {
    final reset = await send('ATZ', timeout: const Duration(seconds: 8));
    version = reset.firstWhere(
      (l) => l.toUpperCase().contains('ELM'),
      orElse: () => reset.isNotEmpty ? reset.last : 'ELM327',
    );
    await send('ATE0'); // echo off
    await send('ATL0'); // linefeeds off
    await send('ATS1'); // keep spaces, easier parsing
    await send('ATH0'); // headers off
    await send('ATAT1'); // adaptive timing
    await send('ATSP0'); // automatic protocol search
    // The first OBD request triggers the protocol search; it can take a while.
    final probe = await send('0100', timeout: const Duration(seconds: 20));
    if (!_hasData(probe, '41 00')) {
      throw ElmException(
        _explainError(probe) ??
            'خودرو پاسخ نداد. سوئیچ را باز کنید (ON) و دوباره امتحان کنید.',
      );
    }
    final dpn = await send('ATDPN');
    protocolNumber = dpn.isNotEmpty ? dpn.first.toUpperCase() : null;
    final dp = await send('ATDP');
    protocolName = dp.isNotEmpty ? dp.first.replaceFirst('AUTO, ', '') : null;
    return protocolName ?? '';
  }

  static bool _hasData(List<String> lines, String prefix) => lines.any(
    (l) => l.replaceAll(' ', '').contains(prefix.replaceAll(' ', '')),
  );

  /// Turns ELM error words into Persian explanations, or null if no error.
  static String? _explainError(List<String> lines) {
    final all = lines.join(' ').toUpperCase();
    if (all.contains('UNABLE TO CONNECT')) {
      return 'آداپتور نتوانست به کامپیوتر خودرو وصل شود. سوئیچ را باز کنید یا ممکن است خودرو OBD-II استاندارد نداشته باشد.';
    }
    if (all.contains('NO DATA')) return 'خودرو برای این درخواست داده‌ای نداد.';
    if (all.contains('CAN ERROR')) {
      return 'خطای شبکه CAN. اتصال آداپتور را بررسی کنید.';
    }
    if (all.contains('BUS ERROR') || all.contains('BUS BUSY')) {
      return 'خطای باس ارتباطی خودرو.';
    }
    if (all.contains('STOPPED')) return 'درخواست متوقف شد.';
    if (all.contains('?')) return 'آداپتور این دستور را نمی‌شناسد.';
    return null;
  }

  /// Sends an OBD request (e.g. "010C") and returns the data bytes of each
  /// responding ECU, with the mode/PID echo bytes still included.
  /// Returns an empty list on NO DATA.
  Future<List<List<int>>> request(
    String obd, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final lines = await send(obd, timeout: timeout);
    final all = lines.join(' ').toUpperCase();
    if (all.contains('NO DATA')) return [];
    final err = _explainError(lines);
    if (err != null) throw ElmException(err);
    return parseMessages(lines);
  }

  /// Groups response lines into messages and converts them to bytes.
  ///
  /// With headers off, single-frame answers are one line per ECU. Multi-frame
  /// CAN answers look like:
  ///   014
  ///   0: 49 02 01 31 47 31
  ///   1: 4A 43 35 34 34 34 52
  ///   2: 37 32 35 32 33 36 37
  static List<List<int>> parseMessages(List<String> lines) {
    final messages = <List<int>>[];
    List<int>? multi;
    int? expected;
    for (final raw in lines) {
      final line = raw.trim().toUpperCase();
      final frame = RegExp(r'^([0-9A-F]):\s*(.*)$').firstMatch(line);
      if (frame != null) {
        multi ??= <int>[];
        multi.addAll(_hexBytes(frame.group(2)!));
        continue;
      }
      // A bare 3-hex-digit line announces the byte count of a multi-frame message.
      if (RegExp(r'^[0-9A-F]{3}$').hasMatch(line)) {
        if (multi != null) messages.add(_trim(multi, expected));
        multi = <int>[];
        expected = int.parse(line, radix: 16);
        continue;
      }
      final bytes = _hexBytes(line);
      if (bytes.isNotEmpty) messages.add(bytes);
    }
    if (multi != null) messages.add(_trim(multi, expected));
    return messages;
  }

  static List<int> _trim(List<int> bytes, int? expected) =>
      expected != null && bytes.length > expected
      ? bytes.sublist(0, expected)
      : bytes;

  static List<int> _hexBytes(String s) {
    final hex = s.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (hex.isEmpty || hex.length.isOdd) return [];
    return [
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
  }

  /// Battery voltage measured by the adapter at the OBD socket.
  Future<String?> batteryVoltage() async {
    final r = await send('ATRV');
    return r.isNotEmpty ? r.first : null;
  }

  Future<void> close() async {
    _closed = true;
    await _sub.cancel();
    await _logController.close();
    await transport.close();
  }
}
