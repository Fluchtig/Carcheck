import '../data/dtc_descriptions.dart';

enum DtcKind { stored, pending, permanent }

/// A diagnostic trouble code such as P0301.
class Dtc {
  const Dtc(this.code, this.kind);
  final String code;
  final DtcKind kind;

  String get description => describeDtc(code);

  @override
  bool operator ==(Object other) =>
      other is Dtc && other.code == code && other.kind == kind;

  @override
  int get hashCode => Object.hash(code, kind);

  @override
  String toString() => code;
}

/// Converts the two raw bytes of a DTC into its text form.
/// The top two bits pick the system letter: P, C, B or U.
String? decodeDtcBytes(int a, int b) {
  if (a == 0 && b == 0) return null;
  const letters = ['P', 'C', 'B', 'U'];
  final letter = letters[(a & 0xC0) >> 6];
  final d1 = (a & 0x30) >> 4;
  final rest = ((a & 0x0F) << 8 | b).toRadixString(16).padLeft(3, '0');
  return '$letter$d1${rest.toUpperCase()}';
}

/// Parses mode 03, 07 or 0A answers. [messages] are the byte messages of each
/// ECU (see Elm327.parseMessages). On CAN the byte after the mode echo is the
/// DTC count; on older protocols every message holds up to three DTCs.
List<Dtc> parseDtcMessages(
  List<List<int>> messages,
  int responseMode, {
  required bool isCan,
  required DtcKind kind,
}) {
  final found = <Dtc>{};
  for (final m in messages) {
    if (m.isEmpty || m[0] != responseMode) continue;
    var start = 1;
    if (isCan) {
      start = 2; // skip count byte
    }
    for (var i = start; i + 1 < m.length; i += 2) {
      final code = decodeDtcBytes(m[i], m[i + 1]);
      if (code != null) found.add(Dtc(code, kind));
    }
  }
  return found.toList();
}
