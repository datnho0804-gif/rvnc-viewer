import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../view_models/viewer_view_model.dart';

/// Moves text between this device and the remote computer. Returns a message
/// about what was done, or null.
Future<String?> showClipboardSheet(
  BuildContext context,
  ViewerViewModel viewModel,
) async {
  viewModel.markClipboardSeen();
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  if (!context.mounted) return null;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ClipboardSheet(
      viewModel: viewModel,
      initialText: data?.text ?? '',
    ),
  );
}

class _ClipboardSheet extends StatefulWidget {
  const _ClipboardSheet({required this.viewModel, required this.initialText});

  final ViewerViewModel viewModel;
  final String initialText;

  @override
  State<_ClipboardSheet> createState() => _ClipboardSheetState();
}

class _ClipboardSheetState extends State<_ClipboardSheet> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _close(String message) => Navigator.of(context).pop(message);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final received = widget.viewModel.remoteClipboard;
    final canSend = _text.text.isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Gửi chữ sang máy tính', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              TextField(
                controller: _text,
                minLines: 2,
                maxLines: 5,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Nhập hoặc dán chữ vào đây',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton(
                      onPressed: canSend
                          ? () {
                              widget.viewModel.typeText(_text.text);
                              _close('Đã gõ vào máy tính');
                            }
                          : null,
                      child: const Text('Gõ vào ngay'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: canSend
                          ? () {
                              widget.viewModel.sendClipboard(_text.text);
                              _close('Đã gửi. Bấm Ctrl+V trên máy tính để dán');
                            }
                          : null,
                      child: const Text('Gửi để dán'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '"Gõ vào ngay" gõ từng chữ tại con trỏ, hợp với tiếng Việt và '
                'ô đăng nhập.',
                style: theme.textTheme.bodySmall,
              ),
              const Divider(height: 36),
              Text('Chữ từ máy tính', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              if (received.isEmpty)
                Text(
                  'Bấm Copy trên máy tính, chữ sẽ hiện ở đây.',
                  style: theme.textTheme.bodySmall,
                )
              else ...<Widget>[
                Text(received, maxLines: 6, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: received)),
                    );
                    _close('Đã chép về điện thoại');
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Chép về điện thoại'),
                ),
              ],
              const SizedBox(height: 8),
              ListenableBuilder(
                listenable: widget.viewModel,
                builder: (_, _) => SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tự chép về điện thoại'),
                  value: widget.viewModel.autoSyncClipboard,
                  onChanged: widget.viewModel.setAutoSyncClipboard,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
