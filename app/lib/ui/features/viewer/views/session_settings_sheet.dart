import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/connection_models.dart';
import '../view_models/viewer_view_model.dart';

/// Session controls bottom sheet: quality, scaling, touch mode, view-only, stats.
class SessionSettingsSheet extends StatelessWidget {
  const SessionSettingsSheet({
    super.key,
    required this.viewModel,
    required this.onResetZoom,
    required this.onDisconnect,
  });

  final ViewerViewModel viewModel;
  final VoidCallback onResetZoom;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final stats = viewModel.stats;
        return SafeArea(
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            minChildSize: 0.5,
            maxChildSize: 0.94,
            builder: (context, scrollController) {
              return ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(20),
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.tune_rounded),
                      const SizedBox(width: 10),
                      Text(
                        'Cài đặt phiên điều khiển',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Telemetry Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          stats.desktopName.isEmpty
                              ? viewModel.connection.name
                              : stats.desktopName,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 14,
                          runSpacing: 6,
                          children: <Widget>[
                            _StatBadge(
                              icon: Icons.aspect_ratio_rounded,
                              label: '${stats.width}×${stats.height}',
                            ),
                            _StatBadge(
                              icon: Icons.speed_rounded,
                              label: '${stats.fps.toStringAsFixed(1)} FPS',
                            ),
                            _StatBadge(
                              icon: Icons.timer_outlined,
                              label: '${stats.latencyMs} ms',
                            ),
                            _StatBadge(
                              icon: Icons.network_check_rounded,
                              label: stats.formattedBandwidth,
                            ),
                            _StatBadge(
                              icon: Icons.color_lens_outlined,
                              label:
                                  'RFB ${stats.protocolVersion} • ${stats.bitsPerPixel}-bit',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  // Image Quality
                  Text(
                    'Chất lượng hình ảnh',
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: QualityPreset.values.map((preset) {
                      final selected = viewModel.quality == preset;
                      return ChoiceChip(
                        label: Text(preset.label),
                        selected: selected,
                        onSelected: (_) => viewModel.setQuality(preset),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    viewModel.quality.description,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 18),
                  // Scaling mode
                  Row(
                    children: <Widget>[
                      Text(
                        'Tỷ lệ hiển thị',
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          onResetZoom();
                          Navigator.of(context).pop();
                        },
                        icon: const Icon(Icons.fit_screen_rounded, size: 18),
                        label: const Text('Đặt lại Zoom'),
                      ),
                    ],
                  ),
                  SegmentedButton<ScalingMode>(
                    segments: ScalingMode.values.map((m) {
                      return ButtonSegment<ScalingMode>(
                        value: m,
                        label: Text(m.label),
                      );
                    }).toList(),
                    selected: <ScalingMode>{viewModel.scalingMode},
                    onSelectionChanged: (sel) {
                      viewModel.setScalingMode(sel.first);
                      onResetZoom();
                    },
                  ),
                  const SizedBox(height: 18),
                  // Input mode
                  Text(
                    'Chế độ cảm ứng & chuột',
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<InputMode>(
                    segments: const <ButtonSegment<InputMode>>[
                      ButtonSegment<InputMode>(
                        value: InputMode.touchpad,
                        icon: Icon(Icons.touch_app_outlined),
                        label: Text('Bàn di chuột'),
                      ),
                      ButtonSegment<InputMode>(
                        value: InputMode.directTouch,
                        icon: Icon(Icons.ads_click_rounded),
                        label: Text('Chạm trực tiếp'),
                      ),
                    ],
                    selected: <InputMode>{viewModel.inputMode},
                    onSelectionChanged: (sel) =>
                        viewModel.setInputMode(sel.first),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    viewModel.inputMode.hint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (viewModel.inputMode == InputMode.touchpad) ...<Widget>[
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        const Text('Độ nhạy con trỏ'),
                        Expanded(
                          child: Slider(
                            value: viewModel.touchpadSensitivity,
                            min: 0.6,
                            max: 2.8,
                            divisions: 11,
                            label:
                                '${viewModel.touchpadSensitivity.toStringAsFixed(1)}x',
                            onChanged: viewModel.setTouchpadSensitivity,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const Divider(height: 24),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.visibility_outlined),
                    title: const Text('Chế độ Chỉ xem (View-only)'),
                    subtitle: const Text(
                      'Tạm khóa chuột & phím gửi đi, chỉ quan sát màn hình',
                    ),
                    value: viewModel.viewOnly,
                    onChanged: viewModel.setViewOnly,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.content_paste_rounded),
                    title: const Text('Tự động đồng bộ Clipboard'),
                    value: viewModel.autoSyncClipboard,
                    onChanged: viewModel.setAutoSyncClipboard,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            viewModel.requestFullRefresh();
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Làm mới ảnh'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                Theme.of(context).colorScheme.error,
                          ),
                          onPressed: () {
                            Navigator.of(context).pop();
                            onDisconnect();
                          },
                          icon: const Icon(Icons.power_settings_new_rounded),
                          label: const Text('Ngắt kết nối'),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 15),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
