import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../obd/dtc.dart';
import '../obd/elm327.dart';
import '../obd/obd_service.dart';
import '../obd/pids.dart';
import 'live_data_tab.dart';

/// Main screen after connecting: status, trouble codes, live data, terminal.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key, required this.service});
  final ObdService service;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  final List<LogEntry> _log = [];
  late final StreamSubscription<LogEntry> _logSub;

  @override
  void initState() {
    super.initState();
    _logSub = widget.service.elm.log.listen((e) {
      if (!mounted) return;
      setState(() {
        _log.add(e);
        if (_log.length > 500) _log.removeAt(0);
      });
    });
  }

  @override
  void dispose() {
    _logSub.cancel();
    widget.service.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text('متصل به ${widget.service.adapterName}'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(icon: Icon(Icons.dashboard_outlined), text: 'وضعیت'),
              Tab(icon: Icon(Icons.warning_amber), text: 'کدهای خطا'),
              Tab(icon: Icon(Icons.speed), text: 'داده زنده'),
              Tab(icon: Icon(Icons.terminal), text: 'ترمینال'),
            ],
          ),
        ),
        body: TabBarView(
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _StatusTab(service: widget.service),
            _DtcTab(service: widget.service),
            LiveDataTab(service: widget.service),
            _TerminalTab(service: widget.service, log: _log),
          ],
        ),
      ),
    );
  }
}

String _errorText(Object e) => e is ElmException ? e.message : '$e';

class _StatusTab extends StatefulWidget {
  const _StatusTab({required this.service});
  final ObdService service;

  @override
  State<_StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends State<_StatusTab>
    with AutomaticKeepAliveClientMixin {
  String? _vin;
  String? _voltage;
  MonitorStatus? _status;
  String? _error;
  bool _loading = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _voltage = await widget.service.elm.batteryVoltage();
      _status = await widget.service.readStatus();
      _vin = await widget.service.readVin().catchError((_) => null);
    } catch (e) {
      _error = _errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = widget.service;
    final mil = _status?.milOn;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(title: Text(_error!)),
            ),
          Card(
            color: mil == true
                ? Colors.orange.shade900
                : mil == false
                ? Colors.green.shade900
                : null,
            child: ListTile(
              leading: const Icon(Icons.engineering, size: 36),
              title: Text(
                mil == null
                    ? 'وضعیت چراغ چک نامشخص'
                    : mil
                    ? 'چراغ چک روشن است'
                    : 'چراغ چک خاموش است',
              ),
              subtitle: _status == null
                  ? null
                  : Text('تعداد کدهای خطای ثبت‌شده: ${_status!.dtcCount}'),
            ),
          ),
          _info('شماره شاسی (VIN)', _vin ?? 'خودرو گزارش نکرد'),
          _info('ولتاژ باتری', _voltage ?? '-'),
          _info('پروتکل ارتباطی', s.protocol ?? '-'),
          _info('آداپتور', '${s.adapterName}  (${s.elm.version ?? ''})'),
          _info('سنسورهای پشتیبانی‌شده', '${s.availablePids.length} مورد'),
        ],
      ),
    );
  }

  Widget _info(String title, String value) => Card(
    child: ListTile(
      title: Text(title),
      subtitle: Text(
        value,
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.right,
        style: const TextStyle(fontSize: 16),
      ),
    ),
  );
}

class _DtcTab extends StatefulWidget {
  const _DtcTab({required this.service});
  final ObdService service;

  @override
  State<_DtcTab> createState() => _DtcTabState();
}

class _DtcTabState extends State<_DtcTab> with AutomaticKeepAliveClientMixin {
  List<Dtc>? _codes;
  String? _error;
  bool _loading = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _codes = await widget.service.readDtcs();
    } catch (e) {
      _error = _errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('پاک کردن کدهای خطا؟'),
          content: const Text(
            'این کار کدهای خطا را پاک و چراغ چک را خاموش می‌کند، ولی ایراد را برطرف نمی‌کند. '
            'اطلاعات آمادگی آلایندگی هم صفر می‌شود و تا چند روز رانندگی دوباره کامل نمی‌شود.\n\n'
            'سوئیچ باید باز باشد و بهتر است موتور خاموش باشد.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('پاک کن'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _loading = true);
    try {
      final done = await widget.service.clearDtcs();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              done ? 'کدهای خطا پاک شد' : 'خودرو پاک کردن را تأیید نکرد. موتور را خاموش و سوئیچ را باز کنید.',
            ),
          ),
        );
      }
    } catch (e) {
      _error = _errorText(e);
    }
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final codes = _codes ?? [];
    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: _loading ? null : _read,
                icon: const Icon(Icons.search),
                label: const Text('خواندن کدها'),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _loading ? null : _clear,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('پاک کردن کدها'),
              ),
            ],
          ),
        ),
        if (_error != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(title: Text(_error!)),
          ),
        Expanded(
          child: _codes == null
              ? const SizedBox()
              : codes.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 64,
                        color: Colors.green,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'هیچ کد خطایی پیدا نشد',
                        style: TextStyle(fontSize: 18),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [for (final c in codes) _DtcCard(dtc: c)],
                ),
        ),
      ],
    );
  }
}

class _DtcCard extends StatelessWidget {
  const _DtcCard({required this.dtc});
  final Dtc dtc;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (dtc.kind) {
      DtcKind.stored => ('ثبت‌شده', Colors.red),
      DtcKind.pending => ('در انتظار', Colors.amber),
      DtcKind.permanent => ('دائمی', Colors.deepPurple),
    };
    return Card(
      child: ListTile(
        leading: Text(
          dtc.code,
          textDirection: TextDirection.ltr,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
          ),
        ),
        title: Text(dtc.description),
        trailing: Chip(
          label: Text(label),
          backgroundColor: color.withValues(alpha: 0.3),
        ),
      ),
    );
  }
}

class _TerminalTab extends StatefulWidget {
  const _TerminalTab({required this.service, required this.log});
  final ObdService service;
  final List<LogEntry> log;

  @override
  State<_TerminalTab> createState() => _TerminalTabState();
}

class _TerminalTabState extends State<_TerminalTab> {
  final _controller = TextEditingController();

  Future<void> _send() async {
    final cmd = _controller.text.trim().toUpperCase();
    if (cmd.isEmpty) return;
    _controller.clear();
    try {
      await widget.service.elm.send(cmd, timeout: const Duration(seconds: 10));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.log.reversed.toList();
    return Column(
      children: [
        Expanded(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(12),
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final e = entries[i];
                return Text(
                  '${e.sent ? '>' : '<'} ${e.text}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    color: e.sent ? Colors.lightBlueAccent : Colors.white70,
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    hintText: 'دستور AT یا OBD، مثلاً 010C',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(onPressed: _send, icon: const Icon(Icons.send)),
            ],
          ),
        ),
      ],
    );
  }
}
