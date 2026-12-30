import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../data/services/lan_scanner.dart';
import '../../../../domain/connection_address.dart';
import '../../../../domain/models/connection_models.dart';

/// Looks for computers with a VNC server on this Wi-Fi and returns the one
/// the user picks.
Future<LanHost?> showLanScanSheet(
  BuildContext context, {
  required List<SavedConnection> saved,
}) =>
    showModalBottomSheet<LanHost>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LanScanSheet(saved: saved),
    );

class _LanScanSheet extends StatefulWidget {
  const _LanScanSheet({required this.saved});

  final List<SavedConnection> saved;

  @override
  State<_LanScanSheet> createState() => _LanScanSheetState();
}

class _LanScanSheetState extends State<_LanScanSheet> {
  LanScanner? _scanner;
  final List<LanHost> _found = <LanHost>[];
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);
  bool _scanning = false;
  bool _noNetwork = false;

  @override
  void initState() {
    super.initState();
    unawaited(_scan());
  }

  @override
  void dispose() {
    _scanner?.cancel();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final scanner = _scanner = LanScanner();
    _progress.value = 0;
    setState(() {
      _found.clear();
      _scanning = true;
      _noNetwork = false;
    });
    final networks = await LanScanner.localPrefixes();
    if (!mounted) return;
    if (networks.isEmpty) {
      setState(() {
        _scanning = false;
        _noNetwork = true;
      });
      return;
    }
    await scanner.scan(
      prefixes: networks,
      onFound: (host) {
        if (mounted) setState(() => _found.add(host));
      },
      onProgress: (value) {
        if (mounted) _progress.value = value;
      },
    );
    if (mounted) setState(() => _scanning = false);
  }

  String _nameOf(LanHost host) {
    for (final c in widget.saved) {
      if (c.mode == ConnectionMode.direct &&
          c.host == host.address &&
          c.port == host.port) {
        return c.name;
      }
    }
    return host.name.isEmpty ? 'Máy tính ${host.address}' : host.name;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Máy tính trong Wi-Fi này', style: text.titleLarge),
                const SizedBox(height: 4),
                Text(_summary, style: text.bodySmall),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ValueListenableBuilder<double>(
              valueListenable: _progress,
              builder: (_, value, _) => Opacity(
                opacity: _scanning ? 1 : 0,
                child: LinearProgressIndicator(
                  value: value,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: <Widget>[
                for (final host in _found)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    leading: const Icon(Icons.desktop_windows_outlined),
                    title: Text(_nameOf(host)),
                    subtitle: Text(
                      ConnectionAddress.formatHost(host.address, host.port),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).pop(host),
                  ),
                if (!_scanning && _found.isEmpty) const _NothingFound(),
              ],
            ),
          ),
          if (!_scanning)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
              child: OutlinedButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tìm lại'),
              ),
            ),
        ],
      ),
    );
  }

  String get _summary {
    if (_noNetwork) return 'Điện thoại chưa vào Wi-Fi hoặc mạng LAN nào.';
    if (_scanning) {
      return _found.isEmpty
          ? 'Đang tìm, mất khoảng 5 giây…'
          : 'Đã thấy ${_found.length} máy, đang tìm tiếp…';
    }
    return _found.isEmpty
        ? 'Không thấy máy nào.'
        : 'Thấy ${_found.length} máy. Chạm vào máy để kết nối.';
  }
}

class _NothingFound extends StatelessWidget {
  const _NothingFound();

  @override
  Widget build(BuildContext context) {
    const checks = <String>[
      'Điện thoại và máy tính vào cùng một mạng.',
      'Máy tính đã cài VNC Server, ví dụ RealVNC, TightVNC hoặc UltraVNC, '
          'và chương trình đang chạy.',
      'Tường lửa của máy tính cho phép cổng 5900.',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Kiểm tra ba điều này rồi tìm lại:',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          for (final check in checks)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(check)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
