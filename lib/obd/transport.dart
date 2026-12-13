import 'dart:typed_data';

/// A byte pipe to an ELM327-compatible adapter (Bluetooth, USB or simulator).
abstract class ObdTransport {
  /// Human readable name shown in the UI.
  String get name;

  /// Raw bytes coming from the adapter.
  Stream<Uint8List> get input;

  Future<void> write(Uint8List data);

  Future<void> close();
}
