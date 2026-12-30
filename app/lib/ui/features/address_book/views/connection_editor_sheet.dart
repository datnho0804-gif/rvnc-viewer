import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/connection_models.dart';

/// Modal sheet for creating or editing a saved Direct / Relay / Demo computer.
class ConnectionEditorSheet extends StatefulWidget {
  const ConnectionEditorSheet({
    super.key,
    this.existing,
    required this.defaultRelayUrl,
    required this.defaultQuality,
  });

  final SavedConnection? existing;
  final String defaultRelayUrl;
  final QualityPreset defaultQuality;

  @override
  State<ConnectionEditorSheet> createState() => _ConnectionEditorSheetState();
}

class _ConnectionEditorSheetState extends State<ConnectionEditorSheet> {
  final _formKey = GlobalKey<FormState>();

  late ConnectionMode _mode;
  late TextEditingController _nameCtrl;
  late TextEditingController _groupCtrl;
  late TextEditingController _hostCtrl;
  late TextEditingController _portCtrl;
  late TextEditingController _relayUrlCtrl;
  late TextEditingController _relayRoomCtrl;
  late TextEditingController _relayCodeCtrl;
  late TextEditingController _passwordCtrl;
  late TextEditingController _notesCtrl;

  late bool _savePassword;
  late bool _viewOnly;
  late QualityPreset _quality;
  bool _obscurePassword = true;

  static const List<String> _suggestedGroups = <String>[
    'Chung',
    'Văn phòng',
    'Nhà xưởng',
    'Cá nhân',
    'Relay Internet',
  ];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _mode = e?.mode ?? ConnectionMode.direct;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _groupCtrl = TextEditingController(text: e?.group ?? 'Văn phòng');
    _hostCtrl = TextEditingController(text: e?.host ?? '');
    _portCtrl = TextEditingController(text: (e?.port ?? 5900).toString());
    _relayUrlCtrl = TextEditingController(
      text: (e?.relayServerUrl.isNotEmpty ?? false)
          ? e!.relayServerUrl
          : widget.defaultRelayUrl,
    );
    _relayRoomCtrl = TextEditingController(text: e?.relayRoomId ?? '');
    _relayCodeCtrl = TextEditingController(text: e?.relayAccessCode ?? '');
    _passwordCtrl = TextEditingController(text: e?.password ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _savePassword = e?.savePassword ?? true;
    _viewOnly = e?.viewOnly ?? false;
    _quality = e?.quality ?? widget.defaultQuality;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _groupCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _relayUrlCtrl.dispose();
    _relayRoomCtrl.dispose();
    _relayCodeCtrl.dispose();
    _passwordCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final port = int.tryParse(_portCtrl.text.trim()) ?? 5900;
    final cleanRoom =
        _relayRoomCtrl.text.trim().replaceAll(RegExp(r'[\s-]'), '');
    final rawName = _nameCtrl.text.trim();
    final fallbackName = switch (_mode) {
      ConnectionMode.direct => '${_hostCtrl.text.trim()}:$port',
      ConnectionMode.relay => 'Relay $cleanRoom',
      ConnectionMode.demo => 'Máy tính mô phỏng (Demo)',
    };

    final result = SavedConnection(
      id: widget.existing?.id ??
          'conn-${DateTime.now().millisecondsSinceEpoch}',
      name: rawName.isNotEmpty ? rawName : fallbackName,
      group: _groupCtrl.text.trim().isEmpty ? 'Chung' : _groupCtrl.text.trim(),
      mode: _mode,
      host: _mode == ConnectionMode.demo ? '127.0.0.1' : _hostCtrl.text.trim(),
      port: port,
      relayServerUrl: _relayUrlCtrl.text.trim(),
      relayRoomId: cleanRoom,
      relayAccessCode: _relayCodeCtrl.text.trim(),
      password: _passwordCtrl.text,
      savePassword: _savePassword,
      viewOnly: _viewOnly,
      quality: _quality,
      lastConnectedAt: widget.existing?.lastConnectedAt,
      thumbnailPath: widget.existing?.thumbnailPath,
      notes: _notesCtrl.text.trim(),
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isEdit = widget.existing != null;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.55,
        maxChildSize: 0.96,
        builder: (context, scrollController) {
          return Column(
            children: <Widget>[
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Row(
                  children: <Widget>[
                    Text(
                      isEdit ? 'Chỉnh sửa kết nối' : 'Thêm máy tính mới',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: Form(
                  key: _formKey,
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.all(18),
                    children: <Widget>[
                      Text(
                        'Chế độ kết nối',
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<ConnectionMode>(
                        segments: const <ButtonSegment<ConnectionMode>>[
                          ButtonSegment<ConnectionMode>(
                            value: ConnectionMode.direct,
                            label: Text('IP / LAN'),
                            icon: Icon(Icons.lan_outlined),
                          ),
                          ButtonSegment<ConnectionMode>(
                            value: ConnectionMode.relay,
                            label: Text('Relay'),
                            icon: Icon(Icons.cloud_outlined),
                          ),
                          ButtonSegment<ConnectionMode>(
                            value: ConnectionMode.demo,
                            label: Text('Demo'),
                            icon: Icon(Icons.science_outlined),
                          ),
                        ],
                        selected: <ConnectionMode>{_mode},
                        onSelectionChanged: (selection) {
                          setState(() {
                            _mode = selection.first;
                            if (_mode == ConnectionMode.demo &&
                                _passwordCtrl.text.isEmpty) {
                              _passwordCtrl.text = 'demo';
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Tên gợi nhớ',
                          hintText: 'VD: Máy X600 Phòng Kiểm Tra',
                          prefixIcon: Icon(Icons.computer_outlined),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _groupCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nhóm / Thư mục',
                          prefixIcon: Icon(Icons.folder_outlined),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: _suggestedGroups.map((g) {
                          return ActionChip(
                            label: Text(g),
                            onPressed: () =>
                                setState(() => _groupCtrl.text = g),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      if (_mode == ConnectionMode.direct) ...<Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _hostCtrl,
                                keyboardType: TextInputType.url,
                                decoration: const InputDecoration(
                                  labelText: 'Địa chỉ IP / Hostname *',
                                  hintText: '192.168.1.100',
                                  prefixIcon: Icon(Icons.dns_outlined),
                                ),
                                validator: (val) {
                                  if (_mode == ConnectionMode.direct &&
                                      (val == null || val.trim().isEmpty)) {
                                    return 'Nhập địa chỉ IP hoặc tên máy';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _portCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Cổng',
                                  hintText: '5900',
                                ),
                                validator: (val) {
                                  final p = int.tryParse(val?.trim() ?? '');
                                  if (p == null || p < 1 || p > 65535) {
                                    return '1..65535';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (_mode == ConnectionMode.relay) ...<Widget>[
                        TextFormField(
                          controller: _relayUrlCtrl,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'Địa chỉ Relay Server *',
                            hintText: 'wss://relay.tenmien.com/ws',
                            prefixIcon: Icon(Icons.public_outlined),
                          ),
                          validator: (val) {
                            if (_mode == ConnectionMode.relay &&
                                (val == null || val.trim().isEmpty)) {
                              return 'Nhập địa chỉ máy chủ Relay';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _relayRoomCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Mã ID phòng Relay (9 số) *',
                            hintText: '482-915-307',
                            prefixIcon: Icon(Icons.tag_outlined),
                          ),
                          validator: (val) {
                            if (_mode == ConnectionMode.relay &&
                                (val == null || val.trim().isEmpty)) {
                              return 'Nhập mã phòng hiển thị trên Host Agent';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _relayCodeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Mã truy cập Relay (tùy chọn)',
                            hintText: 'Để trống nếu Host không đặt mã phòng',
                            prefixIcon: Icon(Icons.vpn_key_outlined),
                          ),
                        ),
                      ],
                      if (_mode == ConnectionMode.demo) ...<Widget>[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primaryContainer
                                .withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: <Widget>[
                              Icon(Icons.info_outline),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Chế độ Mô phỏng chạy máy chủ RFB 3.8 thật trên 127.0.0.1 ngay trong điện thoại (mật khẩu mặc định: demo).',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu VNC',
                          hintText: 'Để trống nếu máy chủ không yêu cầu',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Lưu mật khẩu cho lần kết nối sau'),
                        value: _savePassword,
                        onChanged: (v) => setState(() => _savePassword = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Chế độ Chỉ xem (View-only)'),
                        subtitle: const Text(
                          'Chặn thao tác chuột và bàn phím để tránh bấm nhầm',
                        ),
                        value: _viewOnly,
                        onChanged: (v) => setState(() => _viewOnly = v),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<QualityPreset>(
                        initialValue: _quality,
                        decoration: const InputDecoration(
                          labelText: 'Chất lượng hình ảnh mặc định',
                          prefixIcon: Icon(Icons.high_quality_outlined),
                        ),
                        items: QualityPreset.values.map((q) {
                          return DropdownMenuItem<QualityPreset>(
                            value: q,
                            child: Text(q.label),
                          );
                        }).toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _quality = v);
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _notesCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Ghi chú',
                          hintText: 'Mô tả máy, vị trí đặt máy...',
                          prefixIcon: Icon(Icons.notes_outlined),
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _submit,
                          icon: const Icon(Icons.check_rounded),
                          label: Text(
                            isEdit ? 'Lưu thay đổi' : 'Lưu vào Sổ địa chỉ',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
