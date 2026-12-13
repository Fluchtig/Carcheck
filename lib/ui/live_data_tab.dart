import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../obd/elm327.dart';
import '../obd/obd_service.dart';
import '../obd/pids.dart';

/// Polls the chosen sensors one after another and shows them as gauges.
class LiveDataTab extends StatefulWidget {
  const LiveDataTab({super.key, required this.service});
  final ObdService service;

  @override
  State<LiveDataTab> createState() => _LiveDataTabState();
}

class _LiveDataTabState extends State<LiveDataTab>
    with AutomaticKeepAliveClientMixin {
  late List<Pid> _selected;
  final Map<int, double?> _values = {};
  final Set<int> _unsupported = {};
  bool _running = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _selected = widget.service.availablePids.take(8).toList();
  }

  @override
  void dispose() {
    _running = false;
    super.dispose();
  }

  Future<void> _loop() async {
    var failures = 0;
    while (_running && mounted && !widget.service.elm.isClosed) {
      for (final pid in List<Pid>.of(_selected)) {
        if (!_running || !mounted) return;
        if (_unsupported.contains(pid.code)) continue;
        try {
          final v = await widget.service.readPid(pid);
          failures = 0;
          if (v == null) _unsupported.add(pid.code);
          if (mounted) setState(() => _values[pid.code] = v);
        } on ElmException catch (e) {
          if (++failures >= 5) {
            if (mounted) {
              setState(() {
                _running = false;
                _error = e.message;
              });
            }
            return;
          }
        }
      }
      if (_selected.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  void _toggle() {
    setState(() {
      _running = !_running;
      _error = null;
    });
    if (_running) _loop();
  }

  Future<void> _choose() async {
    final available = widget.service.availablePids;
    final chosen = Set<int>.of(_selected.map((p) => p.code));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setSheet) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            builder: (_, scroll) => ListView(
              controller: scroll,
              children: [
                const ListTile(
                  title: Text(
                    'انتخاب سنسورها',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'هرچه کمتر انتخاب کنید، به‌روزرسانی سریع‌تر است',
                  ),
                ),
                for (final p in available)
                  CheckboxListTile(
                    value: chosen.contains(p.code),
                    title: Text(p.name),
                    subtitle: Text(
                      'PID ${p.hex}  •  ${p.unit}',
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                    ),
                    onChanged: (v) => setSheet(
                      () => v == true
                          ? chosen.add(p.code)
                          : chosen.remove(p.code),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    setState(() {
      _selected = available.where((p) => chosen.contains(p.code)).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final width = MediaQuery.sizeOf(context).width;
    final columns = width > 900
        ? 4
        : width > 600
        ? 3
        : 2;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: _toggle,
                icon: Icon(_running ? Icons.pause : Icons.play_arrow),
                label: Text(_running ? 'توقف' : 'شروع خواندن'),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _choose,
                icon: const Icon(Icons.tune),
                label: Text('سنسورها (${_selected.length})'),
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
          child: GridView.count(
            crossAxisCount: columns,
            childAspectRatio: 1.6,
            padding: const EdgeInsets.all(12),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              for (final p in _selected)
                _Gauge(
                  pid: p,
                  value: _values[p.code],
                  unsupported: _unsupported.contains(p.code),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Gauge extends StatelessWidget {
  const _Gauge({required this.pid, this.value, this.unsupported = false});
  final Pid pid;
  final double? value;
  final bool unsupported;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = value;
    final fraction = v == null
        ? 0.0
        : ((v - pid.min) / (pid.max - pid.min)).clamp(0.0, 1.0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              pid.name,
              style: theme.textTheme.bodyMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              textDirection: TextDirection.ltr,
              children: [
                Text(
                  unsupported
                      ? '—'
                      : v == null
                      ? '...'
                      : v.toStringAsFixed(pid.digits),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 6),
                Text(pid.unit, style: theme.textTheme.bodySmall),
              ],
            ),
            LinearProgressIndicator(value: fraction, minHeight: 6),
          ],
        ),
      ),
    );
  }
}
