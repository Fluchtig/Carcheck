/// Standard OBD-II mode 01 PIDs (SAE J1979) with Persian labels.
class Pid {
  const Pid(
    this.code,
    this.name,
    this.unit,
    this.bytes,
    this.decode, {
    this.min = 0,
    this.max = 100,
    this.digits = 0,
  });

  /// PID number, e.g. 0x0C for engine RPM.
  final int code;
  final String name;
  final String unit;

  /// Number of data bytes the ECU returns.
  final int bytes;
  final double Function(List<int> d) decode;
  final double min;
  final double max;
  final int digits;

  String get hex => code.toRadixString(16).padLeft(2, '0').toUpperCase();
  String get command => '01$hex';
}

double _pct(List<int> d) => d[0] * 100 / 255;
double _temp(List<int> d) => d[0] - 40.0;
double _trim(List<int> d) => d[0] * 100 / 128 - 100;
double _ab(List<int> d) => d[0] * 256.0 + d[1];

const List<Pid> livePids = [
  Pid(0x0C, 'دور موتور', 'rpm', 2, _rpm, max: 8000),
  Pid(0x0D, 'سرعت خودرو', 'km/h', 1, _a, max: 240),
  Pid(0x05, 'دمای آب موتور', '°C', 1, _temp, min: -40, max: 130),
  Pid(0x04, 'بار موتور', '%', 1, _pct),
  Pid(0x11, 'موقعیت دریچه گاز', '%', 1, _pct),
  Pid(0x0F, 'دمای هوای ورودی', '°C', 1, _temp, min: -40, max: 80),
  Pid(0x0B, 'فشار منیفولد (MAP)', 'kPa', 1, _a, max: 255),
  Pid(0x10, 'جریان هوای ورودی (MAF)', 'g/s', 2, _maf, max: 300, digits: 1),
  Pid(0x0E, 'آوانس جرقه', '°', 1, _timing, min: -64, max: 64, digits: 1),
  Pid(
    0x06,
    'اصلاح سوخت کوتاه‌مدت بانک ۱',
    '%',
    1,
    _trim,
    min: -100,
    max: 100,
    digits: 1,
  ),
  Pid(
    0x07,
    'اصلاح سوخت بلندمدت بانک ۱',
    '%',
    1,
    _trim,
    min: -100,
    max: 100,
    digits: 1,
  ),
  Pid(0x14, 'ولتاژ سنسور اکسیژن ۱', 'V', 2, _o2v, max: 1.275, digits: 2),
  Pid(0x15, 'ولتاژ سنسور اکسیژن ۲', 'V', 2, _o2v, max: 1.275, digits: 2),
  Pid(0x2F, 'سطح سوخت', '%', 1, _pct),
  Pid(0x42, 'ولتاژ ماژول کنترل', 'V', 2, _volt, max: 20, digits: 2),
  Pid(0x46, 'دمای محیط', '°C', 1, _temp, min: -40, max: 60),
  Pid(0x5C, 'دمای روغن موتور', '°C', 1, _temp, min: -40, max: 160),
  Pid(0x0A, 'فشار سوخت', 'kPa', 1, _fuelP, max: 765),
  Pid(0x23, 'فشار ریل سوخت', 'kPa', 2, _railP, max: 655350),
  Pid(0x33, 'فشار هوای محیط', 'kPa', 1, _a, max: 255),
  Pid(0x1F, 'زمان روشن بودن موتور', 's', 2, _ab, max: 65535),
  Pid(0x21, 'مسافت با چراغ چک روشن', 'km', 2, _ab, max: 65535),
  Pid(0x31, 'مسافت از آخرین پاک کردن خطا', 'km', 2, _ab, max: 65535),
  Pid(0x5E, 'مصرف سوخت لحظه‌ای', 'L/h', 2, _fuelRate, max: 100, digits: 1),
];

double _a(List<int> d) => d[0].toDouble();
double _rpm(List<int> d) => _ab(d) / 4;
double _maf(List<int> d) => _ab(d) / 100;
double _timing(List<int> d) => d[0] / 2 - 64;
double _o2v(List<int> d) => d[0] / 200;
double _volt(List<int> d) => _ab(d) / 1000;
double _fuelP(List<int> d) => d[0] * 3.0;
double _railP(List<int> d) => _ab(d) * 10;
double _fuelRate(List<int> d) => _ab(d) / 20;

Pid? pidByCode(int code) {
  for (final p in livePids) {
    if (p.code == code) return p;
  }
  return null;
}

/// Decodes a mode 01 response such as [0x41, 0x0C, 0x1A, 0xF8].
/// Returns null when the message is not an answer for [pid].
double? decodePid(Pid pid, List<int> message) {
  if (message.length < 2 + pid.bytes) return null;
  if (message[0] != 0x41 || message[1] != pid.code) return null;
  return pid.decode(message.sublist(2, 2 + pid.bytes));
}

/// Parses the bitmask answers of PIDs 00, 20, 40... into the set of
/// supported PID numbers. [base] is the PID that was asked (0x00, 0x20...).
Set<int> parseSupported(int base, List<int> message) {
  final result = <int>{};
  if (message.length < 6 || message[0] != 0x41 || message[1] != base) {
    return result;
  }
  for (var byte = 0; byte < 4; byte++) {
    for (var bit = 0; bit < 8; bit++) {
      if (message[2 + byte] & (0x80 >> bit) != 0) {
        result.add(base + byte * 8 + bit + 1);
      }
    }
  }
  return result;
}

/// Monitor status (PID 01): check engine lamp state and stored DTC count.
class MonitorStatus {
  MonitorStatus(this.milOn, this.dtcCount);
  final bool milOn;
  final int dtcCount;

  static MonitorStatus? parse(List<int> m) {
    if (m.length < 3 || m[0] != 0x41 || m[1] != 0x01) return null;
    return MonitorStatus(m[2] & 0x80 != 0, m[2] & 0x7F);
  }
}
