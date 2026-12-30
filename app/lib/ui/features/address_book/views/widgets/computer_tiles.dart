import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../domain/models/connection_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand.dart';

/// What a computer tile can ask for.
class ComputerActions {
  const ComputerActions({
    required this.connect,
    required this.edit,
    required this.duplicate,
    required this.delete,
  });

  final ValueChanged<SavedConnection> connect;
  final ValueChanged<SavedConnection> edit;
  final ValueChanged<SavedConnection> duplicate;
  final ValueChanged<SavedConnection> delete;
}

/// How long ago [time] was, the way people say it.
String formatLastUsed(DateTime time, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final passed = today.difference(time);
  if (passed.inMinutes < 1) return 'Vừa dùng xong';
  if (passed.inHours < 1) return '${passed.inMinutes} phút trước';
  if (passed.inHours < 24 && today.day == time.day) {
    return '${passed.inHours} giờ trước';
  }
  final days = DateTime(today.year, today.month, today.day)
      .difference(DateTime(time.year, time.month, time.day))
      .inDays;
  if (days <= 1) return 'Hôm qua';
  if (days < 7) return '$days ngày trước';
  final date = '${time.day}/${time.month}';
  return time.year == today.year ? date : '$date/${time.year}';
}

/// The last picture of a computer's screen, or a wallpaper without one.
class ScreenPreview extends StatelessWidget {
  const ScreenPreview({super.key, required this.connection});

  final SavedConnection connection;

  @override
  Widget build(BuildContext context) {
    final path = connection.thumbnailPath;
    final wallpaper = ScreenWallpaper(seed: connection.id);
    if (path == null) return wallpaper;
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => wallpaper,
    );
  }
}

/// The computer used last, one tap away.
class RecentComputerCard extends StatelessWidget {
  const RecentComputerCard({
    super.key,
    required this.connection,
    required this.actions,
  });

  final SavedConnection connection;
  final ComputerActions actions;

  @override
  Widget build(BuildContext context) {
    return _Frame(
      onTap: () => actions.connect(connection),
      onLongPress: () => showComputerMenu(context, connection, actions),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 620;
          final preview = AspectRatio(
            aspectRatio: 16 / 9,
            child: ScreenPreview(connection: connection),
          );
          final details = Padding(
            padding: EdgeInsets.fromLTRB(wide ? 28 : 18, 14, wide ? 20 : 8, 14),
            child: wide ? _wideDetails(context) : _narrowDetails(context),
          );
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[preview, details],
            );
          }
          // Leave the list below in sight on a phone held sideways.
          final previewWidth = math.min(
            constraints.maxWidth * 0.52,
            MediaQuery.sizeOf(context).height * 0.42 * 16 / 9,
          );
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(width: previewWidth, child: preview),
                Expanded(child: details),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _facts(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final usedAt = connection.lastConnectedAt;
    return <Widget>[
      Text(
        connection.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text.titleLarge,
      ),
      const SizedBox(height: 2),
      _Address(connection),
      if (usedAt != null)
        Text(formatLastUsed(usedAt), style: text.bodySmall),
    ];
  }

  Widget _connectButton() => FilledButton(
        onPressed: () => actions.connect(connection),
        child: const Text('Kết nối'),
      );

  Widget _narrowDetails(BuildContext context) => Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _facts(context),
            ),
          ),
          const SizedBox(width: 12),
          _connectButton(),
          _MenuButton(connection: connection, actions: actions),
        ],
      );

  Widget _wideDetails(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          ..._facts(context),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              _connectButton(),
              const SizedBox(width: 4),
              _MenuButton(connection: connection, actions: actions),
            ],
          ),
        ],
      );
}

/// A saved computer as a small screen.
class ComputerCard extends StatelessWidget {
  const ComputerCard({
    super.key,
    required this.connection,
    required this.actions,
  });

  final SavedConnection connection;
  final ComputerActions actions;

  /// Height of the text under the screen, at normal text size.
  static const double detailsHeight = 66;

  @override
  Widget build(BuildContext context) {
    return _Frame(
      onTap: () => actions.connect(connection),
      onLongPress: () => showComputerMenu(context, connection, actions),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: ScreenPreview(connection: connection)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 0, 8),
            child: Row(
              children: <Widget>[
                Expanded(child: _NameAndAddress(connection)),
                _MenuButton(connection: connection, actions: actions),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A saved computer as a row, for long lists.
class ComputerRow extends StatelessWidget {
  const ComputerRow({
    super.key,
    required this.connection,
    required this.actions,
  });

  final SavedConnection connection;
  final ComputerActions actions;

  @override
  Widget build(BuildContext context) {
    return _Frame(
      onTap: () => actions.connect(connection),
      onLongPress: () => showComputerMenu(context, connection, actions),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                width: 84,
                height: 50,
                child: ScreenPreview(connection: connection),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: _NameAndAddress(connection)),
            _MenuButton(connection: connection, actions: actions),
          ],
        ),
      ),
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({
    required this.child,
    required this.onTap,
    required this.onLongPress,
  });

  final Widget child;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.screenRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: InkWell(onTap: onTap, onLongPress: onLongPress, child: child),
    );
  }
}

class _NameAndAddress extends StatelessWidget {
  const _NameAndAddress(this.connection);

  final SavedConnection connection;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          connection.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        _Address(connection),
      ],
    );
  }
}

class _Address extends StatelessWidget {
  const _Address(this.connection);

  final SavedConnection connection;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Row(
      children: <Widget>[
        if (connection.viewOnly) ...<Widget>[
          Icon(
            Icons.visibility_outlined,
            size: 15,
            color: style?.color,
            semanticLabel: 'Chỉ xem',
          ),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            connection.displayTarget,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.connection, required this.actions});

  final SavedConnection connection;
  final ComputerActions actions;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Tùy chọn cho ${connection.name}',
      icon: const Icon(Icons.more_vert_rounded),
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      onPressed: () => showComputerMenu(context, connection, actions),
    );
  }
}

/// Everything that can be done with one saved computer.
Future<void> showComputerMenu(
  BuildContext context,
  SavedConnection connection,
  ComputerActions actions,
) {
  final isDemo = connection.mode == ConnectionMode.demo;
  return showModalBottomSheet<void>(
    context: context,
    builder: (context) {
      Widget item(
        IconData icon,
        String label,
        ValueChanged<SavedConnection> action, {
        Color? color,
      }) =>
          ListTile(
            leading: Icon(icon, color: color),
            title: Text(
              label,
              style: color == null ? null : TextStyle(color: color),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            onTap: () {
              Navigator.of(context).pop();
              action(connection);
            },
          );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                child: _NameAndAddress(connection),
              ),
              item(Icons.play_arrow_rounded, 'Kết nối', actions.connect),
              item(Icons.edit_outlined, 'Sửa thông tin', actions.edit),
              if (!isDemo)
                item(Icons.copy_rounded, 'Nhân bản', actions.duplicate),
              item(
                Icons.delete_outline_rounded,
                'Xóa khỏi danh sách',
                actions.delete,
                color: Theme.of(context).colorScheme.error,
              ),
            ],
          ),
        ),
      );
    },
  );
}
