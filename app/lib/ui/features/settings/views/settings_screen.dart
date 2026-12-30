import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/connection_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../address_book/view_models/address_book_view_model.dart';
import '../../address_book/views/connection_editor_sheet.dart';

/// App settings. Every change is saved right away.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.viewModel});

  static const String version = '1.1.0';

  final AddressBookViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt')),
      body: ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) {
          final s = viewModel.settings;
          void update(AppSettings next) =>
              unawaited(viewModel.updateSettings(next));
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: <Widget>[
              for (final section in <Widget>[
                _Section(
                  title: 'Giao diện',
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    expandedInsets: EdgeInsets.zero,
                    segments: const <ButtonSegment<int>>[
                      ButtonSegment<int>(value: 0, label: Text('Theo máy')),
                      ButtonSegment<int>(value: 1, label: Text('Sáng')),
                      ButtonSegment<int>(value: 2, label: Text('Tối')),
                    ],
                    selected: <int>{s.themeModeIndex},
                    onSelectionChanged: (v) =>
                        update(s.copyWith(themeModeIndex: v.first)),
                  ),
                ),
                _Section(
                  title: 'Điều khiển',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SegmentedButton<InputMode>(
                        showSelectedIcon: false,
                        expandedInsets: EdgeInsets.zero,
                        segments: <ButtonSegment<InputMode>>[
                          for (final m in InputMode.values)
                            ButtonSegment<InputMode>(
                              value: m,
                              label: Text(m.label),
                            ),
                        ],
                        selected: <InputMode>{s.defaultInputMode},
                        onSelectionChanged: (v) =>
                            update(s.copyWith(defaultInputMode: v.first)),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.defaultInputMode.hint,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (s.defaultInputMode ==
                          InputMode.touchpad) ...<Widget>[
                        const SizedBox(height: 16),
                        SensitivitySlider(
                          value: s.touchpadSensitivity,
                          onChanged: (v) =>
                              update(s.copyWith(touchpadSensitivity: v)),
                        ),
                      ],
                    ],
                  ),
                ),
                _Section(
                  title: 'Chất lượng hình cho máy mới',
                  child: QualityPicker(
                    value: s.defaultQuality,
                    onChanged: (q) => update(s.copyWith(defaultQuality: q)),
                  ),
                ),
                _Section(
                  title: 'Sao chép',
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tự chép về điện thoại'),
                    subtitle: const Text(
                      'Chữ vừa Copy trên máy tính dán được ngay trên điện thoại',
                    ),
                    value: s.autoSyncClipboard,
                    onChanged: (v) => update(s.copyWith(autoSyncClipboard: v)),
                  ),
                ),
                _Section(
                  title: 'Điều khiển qua Internet',
                  child: _RelaySettings(
                    url: s.defaultRelayUrl,
                    onChanged: (url) =>
                        update(viewModel.settings.copyWith(defaultRelayUrl: url)),
                  ),
                ),
                _Section(
                  title: 'Về HP Viewer',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const CompanyLogo(),
                      const SizedBox(height: 14),
                      const Text('Phiên bản $version'),
                      const SizedBox(height: 2),
                      TextButton(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () => showLicensePage(
                          context: context,
                          applicationName: 'HP Viewer',
                          applicationVersion: version,
                        ),
                        child: const Text('Giấy phép mã nguồn mở'),
                      ),
                    ],
                  ),
                ),
              ])
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: section,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
          Material(
            color: theme.colorScheme.surfaceContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.screenRadius),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ],
      ),
    );
  }
}

/// How far the pointer travels for a finger movement.
class SensitivitySlider extends StatelessWidget {
  const SensitivitySlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('Tốc độ con trỏ', style: text.labelMedium),
        Row(
          children: <Widget>[
            Text('Chậm', style: text.bodySmall),
            Expanded(
              child: Slider(
                value: value.clamp(0.5, 3),
                min: 0.5,
                max: 3,
                semanticFormatterCallback: (v) => '${v.toStringAsFixed(1)} lần',
                onChanged: onChanged,
                onChangeEnd: onChangeEnd,
              ),
            ),
            Text('Nhanh', style: text.bodySmall),
          ],
        ),
      ],
    );
  }
}

/// The relay address and how to set one up.
class _RelaySettings extends StatefulWidget {
  const _RelaySettings({required this.url, required this.onChanged});

  final String url;
  final ValueChanged<String> onChanged;

  @override
  State<_RelaySettings> createState() => _RelaySettingsState();
}

class _RelaySettingsState extends State<_RelaySettings> {
  late final TextEditingController _url =
      TextEditingController(text: widget.url);

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final typed = _url.text.trim();
    final relay = typed.isEmpty ? 'wss://ten-may-chu/ws' : typed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          'Khi điện thoại không cùng mạng với máy tính, hai bên gặp nhau qua '
          'một máy chủ Relay của bạn. Không cần mở cổng trên router.',
        ),
        const SizedBox(height: 14),
        Text('Địa chỉ máy chủ Relay', style: text.labelMedium),
        const SizedBox(height: 7),
        TextField(
          controller: _url,
          autocorrect: false,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'wss://ten-may-chu/ws'),
          onChanged: (value) {
            widget.onChanged(value.trim());
            setState(() {});
          },
        ),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Cách cài Relay'),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const _Command(
                step: '1. Trên một máy chủ có Internet, chạy Relay Server:',
                command: 'cd relay && npm install && npm run start:relay',
              ),
              _Command(
                step: '2. Trên máy tính cần điều khiển, chạy Host Agent:',
                command: 'node src/host-agent.mjs --relay $relay '
                    '--vnc 127.0.0.1:5900',
              ),
              const Text(
                '3. Nhập mã 9 số mà Host Agent hiện ra vào ô tìm ở màn hình '
                'chính.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Command extends StatelessWidget {
  const _Command({required this.step, required this.command});

  final String step;
  final String command;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(step),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: SelectableText(
                    command,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.5,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Chép lệnh',
                  icon: const Icon(Icons.copy_rounded, size: 20),
                  onPressed: () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: command)),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã chép lệnh')),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
