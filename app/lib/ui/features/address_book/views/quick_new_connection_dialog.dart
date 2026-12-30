import 'package:material_ui/material_ui.dart';

/// Result returned from [QuickNewConnectionDialog].
sealed class QuickNewConnectionResult {
  const QuickNewConnectionResult();
}

/// User clicked "TẠO" with Address + optional Name.
class QuickCreateEntry extends QuickNewConnectionResult {
  const QuickCreateEntry({
    required this.address,
    required this.name,
    required this.connectImmediately,
  });

  final String address;
  final String name;
  final bool connectImmediately;
}

/// User clicked "Nâng cao" to open the full connection editor (Relay/Password/Group).
class OpenAdvancedEditor extends QuickNewConnectionResult {
  const OpenAdvancedEditor({required this.address, required this.name});

  final String address;
  final String name;
}

/// Clean 2-field "Kết nối mới" dialog modeled directly after RealVNC Viewer.
class QuickNewConnectionDialog extends StatefulWidget {
  const QuickNewConnectionDialog({super.key});

  @override
  State<QuickNewConnectionDialog> createState() =>
      _QuickNewConnectionDialogState();
}

class _QuickNewConnectionDialogState extends State<QuickNewConnectionDialog> {
  final TextEditingController _addressCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  bool _connectImmediately = true;

  bool get _canCreate => _addressCtrl.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _addressCtrl.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    _addressCtrl.removeListener(_onChanged);
    _addressCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_canCreate) return;
    Navigator.of(context).pop(
      QuickCreateEntry(
        address: _addressCtrl.text.trim(),
        name: _nameCtrl.text.trim(),
        connectImmediately: _connectImmediately,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final underline = UnderlineInputBorder(
      borderSide: BorderSide(color: theme.colorScheme.outlineVariant, width: 1.4),
    );
    final focusedUnderline = UnderlineInputBorder(
      borderSide: BorderSide(color: primary, width: 2),
    );

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 14),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Kết nối mới',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Địa chỉ',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextField(
                controller: _addressCtrl,
                autofocus: true,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  filled: false,
                  hintText: '192.0.2.1::80',
                  helperText: 'Hỗ trợ IP, IP::cổng, IP:màn_hình hoặc mã Relay 9 số',
                  helperMaxLines: 2,
                  border: underline,
                  enabledBorder: underline,
                  focusedBorder: focusedUnderline,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Tên',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextField(
                controller: _nameCtrl,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  filled: false,
                  hintText: 'Máy tính của tôi',
                  border: underline,
                  enabledBorder: underline,
                  focusedBorder: focusedUnderline,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Kết nối ngay sau khi tạo'),
                value: _connectImmediately,
                onChanged: (v) =>
                    setState(() => _connectImmediately = v ?? true),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).pop(
                        OpenAdvancedEditor(
                          address: _addressCtrl.text.trim(),
                          name: _nameCtrl.text.trim(),
                        ),
                      );
                    },
                    child: const Text('Nâng cao'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'HỦY',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: _canCreate ? _submit : null,
                    child: const Text(
                      'TẠO',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
