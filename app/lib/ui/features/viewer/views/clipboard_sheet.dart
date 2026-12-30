import 'package:material_ui/material_ui.dart';

import '../view_models/viewer_view_model.dart';

/// Two-way Clipboard synchronization modal sheet for sending and receiving text.
class ClipboardSheet extends StatefulWidget {
  const ClipboardSheet({super.key, required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  State<ClipboardSheet> createState() => _ClipboardSheetState();
}

class _ClipboardSheetState extends State<ClipboardSheet> {
  final TextEditingController _sendCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.viewModel.markClipboardRead();
  }

  @override
  void dispose() {
    _sendCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;

        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.content_paste_go_rounded),
                      const SizedBox(width: 10),
                      Text(
                        'Đồng bộ Clipboard 2 chiều',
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
                  // Incoming from remote machine
                  Text(
                    'Nhận từ máy tính từ xa',
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      vm.remoteClipboard.isEmpty
                          ? 'Chưa nhận văn bản nào từ máy tính từ xa.'
                          : vm.remoteClipboard,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: vm.remoteClipboard.isEmpty
                          ? null
                          : () async {
                              await vm.copyRemoteClipboardToPhone();
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Đã chép vào bộ nhớ điện thoại'),
                                ),
                              );
                            },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Chép vào điện thoại'),
                    ),
                  ),
                  const Divider(height: 24),
                  // Outgoing to remote machine
                  Text(
                    'Gửi văn bản lên máy tính từ xa',
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _sendCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Nhập hoặc dán nội dung muốn gửi lên máy xa...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final sent = await vm.pullPhoneClipboardAndSend();
                            if (!context.mounted) return;
                            if (sent == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Bộ nhớ tạm của điện thoại đang trống.',
                                  ),
                                ),
                              );
                            } else {
                              _sendCtrl.text = sent;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Đã gửi ${sent.length} ký tự lên máy xa!',
                                  ),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.smartphone_rounded, size: 18),
                          label: const Text('Dán từ điện thoại'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            final text = _sendCtrl.text;
                            if (text.isEmpty) return;
                            vm.sendClipboardToRemote(text);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Đã gửi Clipboard lên máy xa'),
                              ),
                            );
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.send_rounded, size: 18),
                          label: const Text('Gửi lên máy xa'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tự động đồng bộ về điện thoại'),
                    subtitle: const Text(
                      'Tự lưu vào bộ nhớ điện thoại khi bạn Copy trên máy xa',
                    ),
                    value: vm.autoSyncClipboard,
                    onChanged: vm.setAutoSyncClipboard,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
