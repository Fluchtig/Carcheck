import 'package:flutter_blue_classic/flutter_blue_classic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:usb_serial/usb_serial.dart';

import '../obd/bluetooth_transport.dart';
import '../obd/obd_service.dart';
import '../obd/simulator_transport.dart';
import '../obd/transport.dart';
import '../obd/usb_transport.dart';
import 'diagnostics_screen.dart';

/// First screen: pick how to reach the ELM327 adapter.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  List<BluetoothDevice> _btDevices = [];
  List<UsbDevice> _usbDevices = [];
  bool _busy = false;
  String? _status;
  int _baudRate = 38400;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _status = null);
    try {
      await [Permission.bluetoothConnect, Permission.bluetoothScan].request();
      if (await BluetoothTransport.isEnabled()) {
        final devices = await BluetoothTransport.pairedDevices();
        // Put likely OBD adapters first.
        devices.sort((a, b) => _score(b).compareTo(_score(a)));
        _btDevices = devices;
      } else {
        _btDevices = [];
        _status = 'بلوتوث خاموش است.';
      }
    } catch (e) {
      _status = 'خطای بلوتوث: $e';
    }
    try {
      _usbDevices = await UsbTransport.devices();
    } catch (_) {
      _usbDevices = [];
    }
    if (mounted) setState(() {});
  }

  int _score(BluetoothDevice d) {
    final n = (d.name ?? '').toUpperCase();
    return [
          'OBD',
          'ELM',
          'VLINK',
          'V-LINK',
          'OBDII',
          'KONNWEI',
          'VGATE',
        ].any(n.contains)
        ? 1
        : 0;
  }

  Future<void> _connect(Future<ObdTransport> Function() open) async {
    setState(() {
      _busy = true;
      _status = 'در حال اتصال به آداپتور...';
    });
    ObdService? service;
    try {
      final transport = await open();
      service = ObdService(transport);
      setState(
        () => _status =
            'در حال شناسایی پروتکل خودرو... (ممکن است تا ۲۰ ثانیه طول بکشد)',
      );
      await service.connect();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DiagnosticsScreen(service: service!),
        ),
      );
      setState(() => _status = null);
    } catch (e) {
      await service?.disconnect().catchError((_) {});
      setState(() => _status = 'اتصال ناموفق: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('CarCheck  |  عیب‌یابی خودرو'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'جستجوی دوباره',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_status != null)
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: ListTile(
                leading: _busy
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      )
                    : const Icon(Icons.info_outline),
                title: Text(_status!),
              ),
            ),
          const _Help(),
          _section(context, Icons.bluetooth, 'آداپتورهای بلوتوث جفت‌شده'),
          if (_btDevices.isEmpty)
            const ListTile(
              title: Text('دستگاهی پیدا نشد'),
              subtitle: Text(
                'آداپتور را در تنظیمات بلوتوث اندروید جفت کنید (رمز معمولاً 1234 یا 0000 است) و دوباره جستجو کنید.',
              ),
            ),
          for (final d in _btDevices)
            Card(
              child: ListTile(
                leading: const Icon(Icons.bluetooth),
                title: Text(d.name ?? 'بدون نام'),
                subtitle: Text(d.address, textDirection: TextDirection.ltr),
                trailing: const Icon(Icons.chevron_left),
                enabled: !_busy,
                onTap: () => _connect(() => BluetoothTransport.connect(d)),
              ),
            ),
          _section(context, Icons.usb, 'آداپتورهای USB'),
          Row(
            children: [
              const Text('سرعت پورت: '),
              DropdownButton<int>(
                value: _baudRate,
                items: const [9600, 38400, 115200, 230400, 500000]
                    .map((b) => DropdownMenuItem(value: b, child: Text('$b')))
                    .toList(),
                onChanged: (v) => setState(() => _baudRate = v ?? 38400),
              ),
            ],
          ),
          if (_usbDevices.isEmpty)
            const ListTile(
              title: Text('دستگاهی پیدا نشد'),
              subtitle: Text(
                'آداپتور USB را با کابل OTG به تبلت وصل کنید و دوباره جستجو کنید.',
              ),
            ),
          for (final d in _usbDevices)
            Card(
              child: ListTile(
                leading: const Icon(Icons.usb),
                title: Text(d.productName ?? d.deviceName),
                subtitle: Text(
                  d.manufacturerName ?? '',
                  textDirection: TextDirection.ltr,
                ),
                trailing: const Icon(Icons.chevron_left),
                enabled: !_busy,
                onTap: () => _connect(
                  () => UsbTransport.connect(d, baudRate: _baudRate),
                ),
              ),
            ),
          _section(context, Icons.science_outlined, 'بدون آداپتور'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.directions_car_filled_outlined),
              title: const Text('حالت شبیه‌ساز'),
              subtitle: const Text(
                'یک خودروی مجازی با چند کد خطا، برای آشنایی با برنامه',
              ),
              trailing: const Icon(Icons.chevron_left),
              enabled: !_busy,
              onTap: () async => _connect(() async => SimulatorTransport()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, IconData icon, String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 8),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}

class _Help extends StatelessWidget {
  const _Help();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: ExpansionTile(
        leading: Icon(Icons.help_outline),
        title: Text('چطور وصل شوم؟'),
        childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '۱. آداپتور ELM327 را به سوکت OBD-II زیر فرمان وصل کنید.\n'
            '۲. سوئیچ را باز کنید (ON) یا موتور را روشن کنید.\n'
            '۳. برای بلوتوث، آداپتور را یک‌بار در تنظیمات اندروید جفت کنید.\n'
            '۴. آداپتور را از فهرست زیر انتخاب کنید.\n\n'
            'نکته: پروتکل OBD-II استاندارد اطلاعات موتور و آلایندگی را می‌دهد. '
            'خطاهای ABS، ایربگ و بعضی گیربکس‌ها پروتکل اختصاصی کارخانه دارند.',
          ),
        ],
      ),
    );
  }
}
