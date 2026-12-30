import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/connection_models.dart';
import '../../address_book/view_models/address_book_view_model.dart';

/// App settings and step-by-step Internet Relay + Host Agent setup guide.
class RelayGuideScreen extends StatefulWidget {
  const RelayGuideScreen({super.key, required this.viewModel});

  final AddressBookViewModel viewModel;

  @override
  State<RelayGuideScreen> createState() => _RelayGuideScreenState();
}

class _RelayGuideScreenState extends State<RelayGuideScreen> {
  late TextEditingController _relayUrlCtrl;
  late InputMode _inputMode;
  late QualityPreset _quality;
  late bool _autoSyncClipboard;
  late int _themeModeIndex;
  late double _sensitivity;

  @override
  void initState() {
    super.initState();
    final s = widget.viewModel.settings;
    _relayUrlCtrl = TextEditingController(text: s.defaultRelayUrl);
    _inputMode = s.defaultInputMode;
    _quality = s.defaultQuality;
    _autoSyncClipboard = s.autoSyncClipboard;
    _themeModeIndex = s.themeModeIndex;
    _sensitivity = s.touchpadSensitivity;
  }

  @override
  void dispose() {
    _relayUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await widget.viewModel.updateSettings(
      AppSettings(
        defaultRelayUrl: _relayUrlCtrl.text.trim(),
        defaultInputMode: _inputMode,
        defaultQuality: _quality,
        autoSyncClipboard: _autoSyncClipboard,
        themeModeIndex: _themeModeIndex,
        touchpadSensitivity: _sensitivity,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã lưu cài đặt ứng dụng')),
    );
  }

  void _copyCommand(String cmd) {
    Clipboard.setData(ClipboardData(text: cmd));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép lệnh vào bộ nhớ tạm')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final relayExample = _relayUrlCtrl.text.trim().isEmpty
        ? 'wss://relay.example.com/ws'
        : _relayUrlCtrl.text.trim();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt & Hướng dẫn Relay'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Lưu'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Cài đặt chung',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _relayUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Relay Server mặc định (WebSocket)',
                      hintText: 'wss://relay.tenmien.com/ws',
                      prefixIcon: Icon(Icons.cloud_queue_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<InputMode>(
                    initialValue: _inputMode,
                    decoration: const InputDecoration(
                      labelText: 'Chế độ cảm ứng mặc định',
                      prefixIcon: Icon(Icons.touch_app_outlined),
                    ),
                    items: InputMode.values
                        .map(
                          (m) => DropdownMenuItem<InputMode>(
                            value: m,
                            child: Text(m.label),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _inputMode = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<QualityPreset>(
                    initialValue: _quality,
                    decoration: const InputDecoration(
                      labelText: 'Chất lượng hình ảnh mặc định',
                      prefixIcon: Icon(Icons.high_quality_outlined),
                    ),
                    items: QualityPreset.values
                        .map(
                          (q) => DropdownMenuItem<QualityPreset>(
                            value: q,
                            child: Text(q.label),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _quality = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Giao diện ứng dụng',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<int>(
                    segments: const <ButtonSegment<int>>[
                      ButtonSegment<int>(value: 0, label: Text('Hệ thống')),
                      ButtonSegment<int>(value: 1, label: Text('Sáng')),
                      ButtonSegment<int>(value: 2, label: Text('Tối')),
                    ],
                    selected: <int>{_themeModeIndex},
                    onSelectionChanged: (sel) =>
                        setState(() => _themeModeIndex = sel.first),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      const Text('Độ nhạy Touchpad'),
                      Expanded(
                        child: Slider(
                          value: _sensitivity,
                          min: 0.6,
                          max: 2.8,
                          divisions: 11,
                          label: '${_sensitivity.toStringAsFixed(1)}x',
                          onChanged: (v) => setState(() => _sensitivity = v),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tự động đồng bộ Clipboard'),
                    value: _autoSyncClipboard,
                    onChanged: (v) => setState(() => _autoSyncClipboard = v),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Lưu cài đặt'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.public_rounded,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Hướng dẫn điều khiển qua Internet (Relay)',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Để điều khiển máy tính qua Internet mà không cần mở port router, repo đi kèm sẵn thư mục relay/ gồm Relay Server và Host Agent:',
                  ),
                  const SizedBox(height: 12),
                  _CommandStep(
                    step: '1. Chạy Relay Server (trên VPS / Render / Fly.io)',
                    command: 'cd relay && npm install && npm run start:relay',
                    onCopy: _copyCommand,
                  ),
                  const SizedBox(height: 10),
                  _CommandStep(
                    step: '2. Chạy Host Agent trên máy tính đích (có cài VNC Server cổng 5900)',
                    command:
                        'node src/host-agent.mjs --relay $relayExample --vnc 127.0.0.1:5900',
                    onCopy: _copyCommand,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '3. Nhập mã ID 9 số hiển thị trên Host Agent vào ô "Kết nối nhanh" ở màn hình chính RVNC Viewer để kết nối ngay!',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommandStep extends StatelessWidget {
  const _CommandStep({
    required this.step,
    required this.command,
    required this.onCopy,
  });

  final String step;
  final String command;
  final void Function(String) onCopy;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(step, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  command,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    color: Color(0xFF7DD3FC),
                    fontSize: 12,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_rounded,
                    size: 18, color: Colors.white70),
                onPressed: () => onCopy(command),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
