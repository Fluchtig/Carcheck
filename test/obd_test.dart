import 'package:carcheck/obd/dtc.dart';
import 'package:carcheck/obd/elm327.dart';
import 'package:carcheck/obd/obd_service.dart';
import 'package:carcheck/obd/pids.dart';
import 'package:carcheck/obd/simulator_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DTC decoding', () {
    test('decodes the four system letters', () {
      expect(decodeDtcBytes(0x01, 0x33), 'P0133');
      expect(decodeDtcBytes(0x41, 0x23), 'C0123');
      expect(decodeDtcBytes(0x92, 0x34), 'B1234');
      expect(decodeDtcBytes(0xC1, 0x00), 'U0100');
      expect(decodeDtcBytes(0, 0), isNull);
    });

    test('parses CAN mode 03 with count byte', () {
      final msgs = Elm327.parseMessages(['43 02 03 01 04 20']);
      final codes = parseDtcMessages(
        msgs,
        0x43,
        isCan: true,
        kind: DtcKind.stored,
      );
      expect(codes.map((c) => c.code), ['P0301', 'P0420']);
    });

    test('parses legacy mode 03 with padding', () {
      final msgs = Elm327.parseMessages([
        '43 01 33 00 00 00 00',
        '43 03 01 01 71 04 20',
      ]);
      final codes = parseDtcMessages(
        msgs,
        0x43,
        isCan: false,
        kind: DtcKind.stored,
      );
      expect(codes.map((c) => c.code), ['P0133', 'P0301', 'P0171', 'P0420']);
    });

    test('parses multi-frame CAN answer', () {
      final msgs = Elm327.parseMessages([
        '00A',
        '0: 43 04 01 33 03 01',
        '1: 04 20 01 71 00 00 00',
      ]);
      expect(msgs.single.length, 10);
      final codes = parseDtcMessages(
        msgs,
        0x43,
        isCan: true,
        kind: DtcKind.stored,
      );
      expect(codes.map((c) => c.code), ['P0133', 'P0301', 'P0420', 'P0171']);
    });

    test('describes known and unknown codes in Persian', () {
      expect(describeDtcFor('P0301'), contains('سیلندر ۱'));
      expect(describeDtcFor('P1234'), contains('اختصاصی'));
      expect(describeDtcFor('C0035'), contains('شاسی'));
    });
  });

  group('PID decoding', () {
    test('engine rpm', () {
      final rpm = pidByCode(0x0C)!;
      expect(decodePid(rpm, [0x41, 0x0C, 0x1A, 0xF8]), 1726);
    });

    test('coolant temperature', () {
      expect(decodePid(pidByCode(0x05)!, [0x41, 0x05, 0x7B]), 83);
    });

    test('rejects answer for other pid', () {
      expect(decodePid(pidByCode(0x05)!, [0x41, 0x0C, 0x7B, 0x00]), isNull);
    });

    test('supported pid bitmask', () {
      final s = parseSupported(0, [0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13]);
      expect(s, containsAll([0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0C, 0x20]));
      expect(s.contains(0x02), isFalse);
    });

    test('check engine lamp status', () {
      final s = MonitorStatus.parse([0x41, 0x01, 0x82, 0x07, 0xE5, 0x00])!;
      expect(s.milOn, isTrue);
      expect(s.dtcCount, 2);
    });
  });

  group('full session against the simulator', () {
    test('connects, reads codes, live data, VIN, and clears codes', () async {
      final service = ObdService(
        SimulatorTransport(responseDelay: const Duration(milliseconds: 1)),
      );
      await service.connect();
      expect(service.elm.isCan, isTrue);
      expect(service.protocol, contains('15765'));
      expect(service.supportedPids, contains(0x0C));

      final codes = await service.readDtcs();
      expect(codes.where((c) => c.kind == DtcKind.stored).map((c) => c.code), [
        'P0301',
        'P0420',
      ]);
      expect(codes.where((c) => c.kind == DtcKind.pending).map((c) => c.code), [
        'P0171',
      ]);

      final rpm = await service.readPid(pidByCode(0x0C)!);
      expect(rpm, inInclusiveRange(700, 3600));

      expect(await service.readVin(), 'WVWZZZ1KZAM000001');

      expect(await service.clearDtcs(), isTrue);
      expect(await service.readDtcs(), isEmpty);
      expect((await service.readStatus())!.milOn, isFalse);
      await service.disconnect();
    });
  });
}

String describeDtcFor(String code) => Dtc(code, DtcKind.stored).description;
