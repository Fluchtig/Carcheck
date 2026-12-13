import 'dart:typed_data';

import 'package:usb_serial/usb_serial.dart';

import 'transport.dart';

/// USB serial transport (ELM327 USB cables use FTDI, CH340, CP210x or PL2303 chips).
class UsbTransport implements ObdTransport {
  UsbTransport._(this.name, this._port);

  @override
  final String name;
  final UsbPort _port;

  static Future<List<UsbDevice>> devices() => UsbSerial.listDevices();

  /// Most adapters use 38400 baud; some clones and OBDLink use 115200.
  static Future<UsbTransport> connect(
    UsbDevice device, {
    int baudRate = 38400,
  }) async {
    final port = await device.create();
    if (port == null || !await port.open()) {
      throw Exception('باز کردن پورت USB ممکن نشد. اجازه دسترسی داده شد؟');
    }
    await port.setDTR(true);
    await port.setRTS(true);
    await port.setPortParameters(
      baudRate,
      UsbPort.DATABITS_8,
      UsbPort.STOPBITS_1,
      UsbPort.PARITY_NONE,
    );
    return UsbTransport._(device.productName ?? device.deviceName, port);
  }

  @override
  Stream<Uint8List> get input => _port.inputStream!;

  @override
  Future<void> write(Uint8List data) => _port.write(data);

  @override
  Future<void> close() async {
    await _port.close();
  }
}
