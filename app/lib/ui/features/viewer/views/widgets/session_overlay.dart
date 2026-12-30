import 'package:material_ui/material_ui.dart';

import '../../../../../data/services/rfb/rfb_protocol.dart';
import '../../../../../domain/models/connection_models.dart';
import '../../../../core/widgets/brand.dart';
import '../../view_models/viewer_view_model.dart';

/// Covers the session until there is a picture: connecting, asking for the
/// password, or explaining what went wrong.
class SessionOverlay extends StatelessWidget {
  const SessionOverlay({
    super.key,
    required this.viewModel,
    required this.onClose,
    required this.onEdit,
  });

  final ViewerViewModel viewModel;
  final VoidCallback onClose;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final phase = viewModel.phase;
    final failed = phase == ViewerPhase.failed;
    return Material(
      color: colors.surface,
      child: SafeArea(
        child: Stack(
          children: <Widget>[
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 48, 28, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    children: <Widget>[
                      OrbitIndicator(
                        active: phase == ViewerPhase.connecting ||
                            phase == ViewerPhase.connected ||
                            phase == ViewerPhase.reconnecting,
                        color: failed ? colors.error : null,
                        child: Icon(
                          failed
                              ? Icons.desktop_access_disabled_rounded
                              : phase == ViewerPhase.needsPassword
                                  ? Icons.lock_outline_rounded
                                  : Icons.desktop_windows_outlined,
                          size: 40,
                          color: failed ? colors.error : colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 28),
                      switch (phase) {
                        ViewerPhase.needsPassword =>
                          _PasswordForm(viewModel: viewModel),
                        ViewerPhase.failed => _Failure(
                            viewModel: viewModel,
                            onEdit: onEdit,
                          ),
                        _ => _Connecting(viewModel: viewModel),
                      },
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: onClose,
                        child: Text(failed ? 'Về màn hình chính' : 'Hủy'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Connecting extends StatelessWidget {
  const _Connecting({required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = viewModel.connection;
    return Semantics(
      liveRegion: true,
      child: Column(
        children: <Widget>[
          Text(
            viewModel.isConnected
                ? 'Đang tải hình từ ${c.name}'
                : 'Đang kết nối tới ${c.name}',
            textAlign: TextAlign.center,
            style: text.titleLarge,
          ),
          if (c.displayTarget != c.name) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              c.displayTarget,
              textAlign: TextAlign.center,
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _PasswordForm extends StatefulWidget {
  const _PasswordForm({required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  State<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<_PasswordForm> {
  final TextEditingController _password = TextEditingController();
  bool _remember = true;
  bool _visible = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (_password.text.isEmpty) return;
    widget.viewModel.submitPassword(_password.text, remember: _remember);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          widget.viewModel.connection.name,
          textAlign: TextAlign.center,
          style: text.titleLarge,
        ),
        const SizedBox(height: 20),
        Text('Mật khẩu VNC', style: text.labelMedium),
        const SizedBox(height: 7),
        TextField(
          key: const ValueKey<String>('session-password'),
          controller: _password,
          autofocus: true,
          obscureText: !_visible,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _submit(),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            helperText: 'Mật khẩu đã đặt trong VNC Server, '
                'không phải mật khẩu Windows',
            errorText:
                widget.viewModel.passwordWasWrong && _password.text.isEmpty
                    ? 'Mật khẩu chưa đúng. Nhập lại mật khẩu đã đặt trong '
                        'VNC Server.'
                    : null,
            suffixIcon: IconButton(
              tooltip: _visible ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
              icon: Icon(
                _visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: () => setState(() => _visible = !_visible),
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: const Text('Nhớ mật khẩu'),
          value: _remember,
          onChanged: (v) => setState(() => _remember = v),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _password.text.isEmpty ? null : _submit,
          child: const Text('Kết nối'),
        ),
      ],
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.viewModel, required this.onEdit});

  final ViewerViewModel viewModel;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final error = viewModel.error;
    final c = viewModel.connection;
    final canEdit = c.mode != ConnectionMode.demo;
    final needsEdit = error?.kind == RfbErrorKind.other &&
        c.mode == ConnectionMode.relay &&
        c.relayServerUrl.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Không kết nối được ${c.name}',
          textAlign: TextAlign.center,
          style: text.titleLarge,
        ),
        const SizedBox(height: 10),
        Text(
          error?.message ?? 'Kết nối đã đóng.',
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        const SizedBox(height: 26),
        if (!needsEdit)
          FilledButton.icon(
            onPressed: viewModel.connect,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Thử lại'),
          ),
        if (canEdit) ...<Widget>[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Sửa địa chỉ'),
          ),
        ],
      ],
    );
  }
}
