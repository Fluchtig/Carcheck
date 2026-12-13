import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_blue_classic/flutter_blue_classic.dart';

import 'transport.dart';

/// Bluetooth Classic (SPP) transport, used by most ELM327 Bluetooth adapters.
class BluetoothTransport implements ObdTransport {
  BluetoothTransport._(this.name, this._connection);

  @override
  final String name;
  final BluetoothConnection _connection;

  static final FlutterBlueClassic _bt = FlutterBlueClassic();

  static Future<bool> isEnabled() => _bt.isEnabled;

  static Future<bool> turnOn() => _bt.turnOn();

  /// Adapters must be paired in Android settings first (PIN is usually 1234 or 0000).
  static Future<List<BluetoothDevice>> pairedDevices() async =>
      await _bt.bondedDevices ?? <BluetoothDevice>[];

  static Future<BluetoothTransport> connect(BluetoothDevice device) async {
    final connection = await _bt
        .connect(device.address)
        .timeout(const Duration(seconds: 15));
    if (connection == null || !connection.isConnected) {
      throw Exception('اتصال بلوتوث برقرار نشد');
    }
    return BluetoothTransport._(device.name ?? device.address, connection);
  }

  @override
  Stream<Uint8List> get input => _connection.input!;

  @override
  Future<void> write(Uint8List data) async {
    _connection.output.add(data);
    await _connection.output.allSent;
  }

  @override
  Future<void> close() async {
    try {
      await _connection.finish();
    } catch (_) {
      _connection.close();
    }
  }
}
