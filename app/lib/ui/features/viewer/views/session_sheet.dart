import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/connection_models.dart';
import '../../../core/widgets/sheet_title.dart';
import '../../address_book/views/connection_editor_sheet.dart';
import '../../settings/views/settings_screen.dart';
import '../view_models/viewer_view_model.dart';
import 'widgets/touchpad.dart';

/// What the user picked in the session sheet that the viewer has to do.
enum SessionAction { screenshot, disconnect }

/// Control and picture settings for the running session.
Future<SessionAction?> showSessionSheet(
  BuildContext context,
  ViewerViewModel viewModel,
) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return showModalBottomSheet<SessionAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SessionSheet(viewModel: viewModel, dpr: dpr),
  );
}

enum _Control { touchpad, direct, viewOnly }

class _SessionSheet extends StatelessWidget {
  const _SessionSheet({required this.viewModel, required this.dpr});

  final ViewerViewModel viewModel;
  final double dpr;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final vm = viewModel;
        final text = Theme.of(context).textTheme;
        final control = vm.viewOnly
            ? _Control.viewOnly
            : vm.inputMode == InputMode.touchpad
                ? _Control.touchpad
                : _Control.direct;
        final settings = SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _Figures(viewModel: vm),
                const _Heading('Cách điều khiển'),
                SegmentedButton<_Control>(
                  showSelectedIcon: false,
                  expandedInsets: EdgeInsets.zero,
                  segments: const <ButtonSegment<_Control>>[
                    ButtonSegment<_Control>(
                      value: _Control.touchpad,
                      label: Text('Bàn di chuột'),
                    ),
                    ButtonSegment<_Control>(
                      value: _Control.direct,
                      label: Text('Chạm thẳng'),
                    ),
                    ButtonSegment<_Control>(
                      value: _Control.viewOnly,
                      label: Text('Chỉ xem'),
                    ),
                  ],
                  selected: <_Control>{control},
                  onSelectionChanged: (v) => switch (v.first) {
                    _Control.touchpad => vm.setInputMode(InputMode.touchpad),
                    _Control.direct => vm.setInputMode(InputMode.directTouch),
                    _Control.viewOnly => vm.setViewOnly(),
                  },
                ),
                const SizedBox(height: 10),
                Text(
                  control == _Control.viewOnly
                      ? 'Không gửi chuột và bàn phím. Vuốt để dời hình, chụm '
                          '2 ngón để phóng to.'
                      : vm.inputMode.hint,
                  style: text.bodySmall,
                ),
                if (control == _Control.touchpad) ...<Widget>[
                  const SizedBox(height: 14),
                  SensitivitySlider(
                    value: vm.sensitivity,
                    onChanged: vm.setSensitivity,
                    onChangeEnd: (_) => vm.saveSensitivity(),
                  ),
                ],
                const _Heading('Cỡ hình'),
                SegmentedButton<ScalingMode>(
                  showSelectedIcon: false,
                  expandedInsets: EdgeInsets.zero,
                  segments: <ButtonSegment<ScalingMode>>[
                    for (final m in ScalingMode.values)
                      ButtonSegment<ScalingMode>(
                        value: m,
                        label: Text(m.label),
                      ),
                  ],
                  selected: <ScalingMode>{vm.scalingMode},
                  onSelectionChanged: (v) => vm.setScalingMode(v.first),
                ),
                const _Heading('Chất lượng hình'),
                QualityPicker(value: vm.quality, onChanged: vm.setQuality),
                const SizedBox(height: 16),
                if (vm.stats.value.canResizeDesktop)
                  _Item(
                    icon: Icons.aspect_ratio_rounded,
                    title: 'Khớp độ phân giải với màn hình này',
                    subtitle: 'Đổi cỡ màn hình máy tính cho vừa khung đang '
                        'xem, hình nét hơn',
                    onTap: () {
                      vm.matchDesktopToView(dpr);
                      Navigator.of(context).pop();
                    },
                  ),
                _Item(
                  icon: Icons.photo_camera_outlined,
                  title: 'Chụp màn hình máy tính',
                  onTap: () =>
                      Navigator.of(context).pop(SessionAction.screenshot),
                ),
                _Item(
                  icon: Icons.refresh_rounded,
                  title: 'Tải lại hình',
                  onTap: () {
                    vm.refreshPicture();
                    Navigator.of(context).pop();
                  },
                ),
                if (control != _Control.viewOnly)
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      leading: const Icon(Icons.gesture_rounded),
                      title: const Text('Các cử chỉ'),
                      expandedAlignment: Alignment.centerLeft,
                      childrenPadding:
                          const EdgeInsets.only(left: 40, bottom: 12),
                      children: <Widget>[
                        GestureList(
                          gestures: control == _Control.touchpad
                              ? GestureList.touchpad
                              : GestureList.direct,
                        ),
                      ],
                    ),
                  ),
                _Item(
                  icon: Icons.logout_rounded,
                  title: 'Ngắt kết nối',
                  color: Theme.of(context).colorScheme.error,
                  onTap: () =>
                      Navigator.of(context).pop(SessionAction.disconnect),
                ),
              ],
            ),
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SheetTitle(vm.connection.name),
              Flexible(child: settings),
            ],
          ),
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Text(label, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: color),
        title: Text(
          title,
          style: color == null ? null : TextStyle(color: color),
        ),
        subtitle: subtitle == null ? null : Text(subtitle!),
        onTap: onTap,
      );
}

/// Live figures of the connection.
class _Figures extends StatelessWidget {
  const _Figures({required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VncSessionStats>(
      valueListenable: viewModel.stats,
      builder: (context, s, _) => Wrap(
        spacing: 24,
        runSpacing: 10,
        children: <Widget>[
          _Figure('Độ phân giải', '${s.width} × ${s.height}'),
          _Figure('Màu', '${s.bitsPerPixel}-bit'),
          _Figure('Độ trễ', s.latencyText),
          _Figure('Tốc độ', '${s.fps.toStringAsFixed(0)} hình/giây'),
          _Figure('Dữ liệu', s.formattedBandwidth),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: text.bodySmall),
        Text(
          value,
          style: text.titleSmall?.copyWith(
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
