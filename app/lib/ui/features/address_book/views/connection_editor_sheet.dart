import 'package:material_ui/material_ui.dart';

import '../../../../domain/connection_address.dart';
import '../../../../domain/models/connection_models.dart';
import '../../../core/widgets/sheet_title.dart';

/// What the user decided in the editor.
class EditorResult {
  const EditorResult(this.connection, {required this.connectNow});

  final SavedConnection connection;
  final bool connectNow;
}

/// Adds a computer, or edits [existing]. Address and password are enough;
/// everything else has a sensible default.
Future<EditorResult?> showConnectionEditor(
  BuildContext context, {
  required String newId,
  required AppSettings settings,
  required List<String> groups,
  SavedConnection? existing,
  bool isNew = false,
}) =>
    showModalBottomSheet<EditorResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EditorSheet(
        newId: newId,
        settings: settings,
        groups: groups,
        existing: existing,
        isNew: isNew || existing == null,
      ),
    );

class _EditorSheet extends StatefulWidget {
  const _EditorSheet({
    required this.newId,
    required this.settings,
    required this.groups,
    required this.existing,
    required this.isNew,
  });

  final String newId;
  final AppSettings settings;
  final List<String> groups;
  final SavedConnection? existing;
  final bool isNew;

  @override
  State<_EditorSheet> createState() => _EditorSheetState();
}

class _EditorSheetState extends State<_EditorSheet> {
  late final SavedConnection _start = widget.existing ??
      SavedConnection(
        id: widget.newId,
        name: '',
        quality: widget.settings.defaultQuality,
      );

  late final TextEditingController _address =
      TextEditingController(text: _initialAddress());
  late final TextEditingController _name =
      TextEditingController(text: _start.name);
  late final TextEditingController _password =
      TextEditingController(text: _start.password);
  late final TextEditingController _relayUrl = TextEditingController(
    text: _start.relayServerUrl.isEmpty
        ? widget.settings.defaultRelayUrl
        : _start.relayServerUrl,
  );
  late final TextEditingController _relayCode =
      TextEditingController(text: _start.relayAccessCode);
  late final TextEditingController _group =
      TextEditingController(text: _start.group);
  late final TextEditingController _notes =
      TextEditingController(text: _start.notes);

  late QualityPreset _quality = _start.quality;
  late bool _viewOnly = _start.viewOnly;
  bool _showPassword = false;
  bool _showErrors = false;

  bool get _isDemo => _start.mode == ConnectionMode.demo;

  String _initialAddress() {
    final c = widget.existing;
    if (c == null) return '';
    return switch (c.mode) {
      ConnectionMode.demo => 'demo',
      ConnectionMode.relay => ConnectionAddress.formatRelayCode(c.relayRoomId),
      ConnectionMode.direct => ConnectionAddress.formatHost(c.host, c.port),
    };
  }

  ConnectionAddress? get _parsed => ConnectionAddress.tryParse(_address.text);
  bool get _isRelay => _parsed?.mode == ConnectionMode.relay;
  bool get _relayUrlOk =>
      !_isRelay || (Uri.tryParse(_relayUrl.text.trim())?.host ?? '') != '';

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _address,
      _name,
      _password,
      _relayUrl,
      _relayCode,
      _group,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save({required bool connectNow}) {
    final address = _parsed;
    if (address == null || !_relayUrlOk) {
      setState(() => _showErrors = true);
      return;
    }
    final name = _name.text.trim();
    final group = _group.text.trim();
    Navigator.of(context).pop(
      EditorResult(
        _start.copyWith(
          name: name.isEmpty ? _defaultName(address) : name,
          mode: address.mode,
          host: address.host,
          port: address.port,
          relayRoomId: address.relayRoomId,
          relayServerUrl: _isRelay ? _relayUrl.text.trim() : '',
          relayAccessCode: _isRelay ? _relayCode.text.trim() : '',
          password: _password.text,
          savePassword: _password.text.isNotEmpty || _start.savePassword,
          group: group.isEmpty ? 'Chung' : group,
          notes: _notes.text.trim(),
          quality: _quality,
          viewOnly: _viewOnly,
        ),
        connectNow: connectNow,
      ),
    );
  }

  static String _defaultName(ConnectionAddress address) =>
      address.mode == ConnectionMode.relay
          ? 'Máy ${address.label}'
          : address.label;

  String get _addressHelp {
    final address = _parsed;
    return switch (address?.mode) {
      ConnectionMode.direct => 'Kết nối trực tiếp, cổng ${address!.port}',
      ConnectionMode.relay => 'Kết nối qua Internet bằng mã Relay',
      _ => 'IP như 192.168.1.25, tên máy, hoặc mã Relay 9 số',
    };
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SheetTitle(widget.isNew ? 'Thêm máy' : 'Sửa ${_start.name}'),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (!_isDemo) ...<Widget>[
                      _Labelled(
                        'Địa chỉ',
                        TextField(
                          key: const ValueKey<String>('editor-address'),
                          controller: _address,
                          autofocus: widget.existing == null,
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: '192.168.1.25',
                            helperText: _addressHelp,
                            errorText: _showErrors && _parsed == null
                                ? 'Địa chỉ chưa đúng. Nhập IP, tên máy hoặc '
                                    'mã Relay 9 số.'
                                : null,
                          ),
                        ),
                      ),
                      if (_isRelay) ...<Widget>[
                        _Labelled(
                          'Máy chủ Relay',
                          TextField(
                            controller: _relayUrl,
                            autocorrect: false,
                            keyboardType: TextInputType.url,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: 'wss://ten-may-chu/ws',
                              helperText:
                                  'Địa chỉ dùng khi chạy Host Agent trên máy tính',
                              errorText: _showErrors && !_relayUrlOk
                                  ? 'Nhập địa chỉ bắt đầu bằng wss:// hoặc ws://'
                                  : null,
                            ),
                          ),
                        ),
                        _Labelled(
                          'Mã truy cập Relay (nếu có đặt)',
                          TextField(
                            controller: _relayCode,
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.next,
                          ),
                        ),
                      ],
                    ],
                    _Labelled(
                      'Mật khẩu VNC',
                      TextField(
                        controller: _password,
                        obscureText: !_showPassword,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          hintText: 'Để trống thì hỏi khi kết nối',
                          suffixIcon: IconButton(
                            tooltip:
                                _showPassword ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                            onPressed: () => setState(
                              () => _showPassword = !_showPassword,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _Labelled(
                      'Tên gợi nhớ',
                      TextField(
                        key: const ValueKey<String>('editor-name'),
                        controller: _name,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          hintText: 'Ví dụ: Máy phòng điều khiển',
                        ),
                      ),
                    ),
                    _moreOptions(context),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _save(connectNow: false),
                      child: const Text('Lưu'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _save(connectNow: true),
                      child: const Text('Kết nối'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moreOptions(BuildContext context) {
    final groups = <String>{'Chung', ...widget.groups}.toList();
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: const Text('Tùy chọn khác'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 4),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Labelled(
            'Nhóm',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  controller: _group,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Ví dụ: Xưởng 1',
                  ),
                ),
                if (groups.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      children: <Widget>[
                        for (final g in groups)
                          ActionChip(
                            label: Text(g),
                            onPressed: () => setState(() => _group.text = g),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _Labelled(
            'Chất lượng hình',
            QualityPicker(
              value: _quality,
              onChanged: (q) => setState(() => _quality = q),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Chỉ xem'),
            subtitle: const Text(
              'Không gửi chuột và bàn phím, tránh bấm nhầm khi theo dõi',
            ),
            value: _viewOnly,
            onChanged: (v) => setState(() => _viewOnly = v),
          ),
          const SizedBox(height: 12),
          _Labelled(
            'Ghi chú',
            TextField(controller: _notes, minLines: 1, maxLines: 4),
          ),
        ],
      ),
    );
  }
}

class _Labelled extends StatelessWidget {
  const _Labelled(this.label, this.child);

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 7),
          child,
        ],
      ),
    );
  }
}

/// Picks a picture quality and explains the current choice.
class QualityPicker extends StatelessWidget {
  const QualityPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final QualityPreset value;
  final ValueChanged<QualityPreset> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            for (final q in QualityPreset.values)
              ChoiceChip(
                label: Text(q.label),
                selected: q == value,
                onSelected: (_) => onChanged(q),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(value.description, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
