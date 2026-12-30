import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../domain/models/connection_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/rvnc_logo.dart';
import '../../settings/views/relay_guide_screen.dart';
import '../../viewer/views/viewer_screen.dart';
import '../view_models/address_book_view_model.dart';
import 'connection_editor_sheet.dart';
import 'quick_new_connection_dialog.dart';

/// Main HP Viewer Address Book screen modeled after RealVNC Viewer.
class AddressBookScreen extends StatefulWidget {
  const AddressBookScreen({
    super.key,
    required this.viewModel,
    required this.repository,
  });

  final AddressBookViewModel viewModel;
  final ConnectionRepository repository;

  @override
  State<AddressBookScreen> createState() => _AddressBookScreenState();
}

class _AddressBookScreenState extends State<AddressBookScreen> {
  final TextEditingController _quickConnectCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;

  @override
  void dispose() {
    _quickConnectCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openQuickCreateDialog() async {
    final result = await showDialog<QuickNewConnectionResult>(
      context: context,
      builder: (_) => const QuickNewConnectionDialog(),
    );
    if (!mounted || result == null) return;

    if (result is OpenAdvancedEditor) {
      final draft = result.address.isNotEmpty
          ? widget.viewModel.parseQuickConnect(
              result.address,
              customName: result.name,
            )
          : null;
      await _openEditor(draft);
      return;
    }

    if (result is QuickCreateEntry) {
      final parsed = widget.viewModel.parseQuickConnect(
        result.address,
        customName: result.name,
      );
      if (parsed == null) return;
      if (parsed.mode != ConnectionMode.demo) {
        await widget.viewModel.saveConnection(parsed);
      }
      if (result.connectImmediately && mounted) {
        await _connectTo(parsed);
      }
    }
  }

  Future<void> _openEditor([SavedConnection? existing]) async {
    final saved = await showModalBottomSheet<SavedConnection>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ConnectionEditorSheet(
        existing: existing,
        defaultRelayUrl: widget.viewModel.settings.defaultRelayUrl,
        defaultQuality: widget.viewModel.settings.defaultQuality,
      ),
    );
    if (saved != null) {
      await widget.viewModel.saveConnection(saved);
    }
  }

  Future<void> _connectTo(SavedConnection conn) async {
    var runtimePassword = conn.password;
    if (!conn.savePassword && conn.mode != ConnectionMode.demo) {
      final entered = await _promptPassword(conn.name);
      if (entered == null) return;
      runtimePassword = entered;
    }

    if (!mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ViewerScreen(
          connection: conn,
          repository: widget.repository,
          runtimePassword: runtimePassword,
        ),
      ),
    );
    if (mounted) {
      // Refresh thumbnails & last-connected timestamps after returning
      await widget.viewModel.load();
    }
  }

  Future<String?> _promptPassword(String machineName) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Mật khẩu VNC • $machineName'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nhập mật khẩu VNC',
            hintText: 'Để trống nếu không yêu cầu mật khẩu',
          ),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(ctrl.text),
            child: const Text('Kết nối'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _handleQuickConnect() async {
    final parsed = widget.viewModel.parseQuickConnect(_quickConnectCtrl.text);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nhập IP:5900, mã Relay 9 số (VD: 482-915-307) hoặc gõ "demo"',
          ),
        ),
      );
      return;
    }
    if (parsed.mode != ConnectionMode.demo) {
      await widget.viewModel.saveConnection(parsed);
    }
    _quickConnectCtrl.clear();
    await _connectTo(parsed);
  }

  Future<void> _confirmDelete(SavedConnection conn) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa máy khỏi Sổ địa chỉ?'),
        content: Text('Bạn có chắc muốn xóa "${conn.name}" không?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.viewModel.deleteConnection(conn.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        final items = vm.filteredConnections;

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: _showSearch
                ? TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Tìm tên máy, IP, mã Relay, nhóm...',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: vm.setSearchQuery,
                  )
                : const Row(
                    children: <Widget>[
                      RvncLogo(size: 30, wide: true),
                      SizedBox(width: 10),
                      Text(
                        'HP Viewer',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
            actions: <Widget>[
              IconButton(
                tooltip: _showSearch ? 'Đóng tìm kiếm' : 'Tìm kiếm máy',
                icon: Icon(_showSearch ? Icons.close : Icons.search_rounded),
                onPressed: () {
                  setState(() {
                    _showSearch = !_showSearch;
                    if (!_showSearch) {
                      _searchCtrl.clear();
                      vm.setSearchQuery('');
                    }
                  });
                },
              ),
              IconButton(
                tooltip: vm.isGridView ? 'Xem dạng danh sách' : 'Xem dạng lưới',
                icon: Icon(
                  vm.isGridView
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                ),
                onPressed: vm.toggleLayout,
              ),
              IconButton(
                tooltip: 'Cài đặt & Hướng dẫn Relay',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => RelayGuideScreen(viewModel: vm),
                    ),
                  );
                },
              ),
            ],
          ),
          body: vm.isLoading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: <Widget>[
                    // Quick Connect Bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _quickConnectCtrl,
                              textInputAction: TextInputAction.go,
                              onSubmitted: (_) => _handleQuickConnect(),
                              decoration: const InputDecoration(
                                hintText:
                                    '192.0.2.1::80, mã Relay 9 số hoặc "demo"...',
                                prefixIcon: Icon(Icons.bolt_rounded),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _handleQuickConnect,
                            child: const Text('Kết nối'),
                          ),
                        ],
                      ),
                    ),

                    // Group Filter Chips
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        scrollDirection: Axis.horizontal,
                        itemCount: vm.groups.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final g = vm.groups[index];
                          final selected = vm.selectedGroup == g;
                          return ChoiceChip(
                            label: Text(g),
                            selected: selected,
                            onSelected: (_) => vm.setSelectedGroup(g),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Connections Grid / List
                    Expanded(
                      child: items.isEmpty
                          ? _buildEmptyState(context)
                          : (vm.isGridView
                              ? GridView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                      16, 8, 16, 96),
                                  gridDelegate:
                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 12,
                                    crossAxisSpacing: 12,
                                    childAspectRatio: 0.88,
                                  ),
                                  itemCount: items.length,
                                  itemBuilder: (context, i) =>
                                      _ConnectionGridCard(
                                    connection: items[i],
                                    onConnect: () => _connectTo(items[i]),
                                    onEdit: () => _openEditor(items[i]),
                                    onDuplicate: () =>
                                        vm.duplicateConnection(items[i]),
                                    onDelete: () => _confirmDelete(items[i]),
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(
                                      16, 8, 16, 96),
                                  itemCount: items.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, i) =>
                                      _ConnectionListTile(
                                    connection: items[i],
                                    onConnect: () => _connectTo(items[i]),
                                    onEdit: () => _openEditor(items[i]),
                                    onDuplicate: () =>
                                        vm.duplicateConnection(items[i]),
                                    onDelete: () => _confirmDelete(items[i]),
                                  ),
                                )),
                    ),
                  ],
                ),
          floatingActionButton: FloatingActionButton(
            tooltip: 'Kết nối mới',
            backgroundColor: const Color(0xFF1E8E3E),
            foregroundColor: Colors.white,
            shape: const CircleBorder(),
            onPressed: _openQuickCreateDialog,
            child: const Icon(Icons.add_rounded, size: 30),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const RvncLogo(size: 58, wide: true),
            const SizedBox(height: 16),
            Text(
              'Không tìm thấy máy tính phù hợp',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Nhấn nút "+" để thêm máy nhanh (IP::cổng) hoặc gõ "demo" vào ô kết nối nhanh.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

Color _modeColor(ConnectionMode mode) => switch (mode) {
      ConnectionMode.direct => AppTheme.primaryBlue,
      ConnectionMode.relay => AppTheme.relayViolet,
      ConnectionMode.demo => AppTheme.demoEmerald,
    };

String _formatLastConnected(DateTime? dt) {
  if (dt == null) return 'Chưa kết nối';
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'Vừa xong';
  if (diff.inHours < 1) return '${diff.inMinutes} phút trước';
  if (diff.inDays < 1) return '${diff.inHours} giờ trước';
  return '${dt.day}/${dt.month}/${dt.year}';
}

class _ConnectionGridCard extends StatelessWidget {
  const _ConnectionGridCard({
    required this.connection,
    required this.onConnect,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
  });

  final SavedConnection connection;
  final VoidCallback onConnect;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final badgeColor = _modeColor(connection.mode);
    final thumbFile = connection.thumbnailPath != null
        ? File(connection.thumbnailPath!)
        : null;
    final hasThumb = thumbFile != null && thumbFile.existsSync();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onConnect,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Desktop Preview Thumbnail
            Expanded(
              flex: 5,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (hasThumb)
                    Image.file(
                      thumbFile,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) =>
                          _PreviewPlaceholder(mode: connection.mode),
                    )
                  else
                    _PreviewPlaceholder(mode: connection.mode),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        connection.mode.shortBadge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                  if (connection.viewOnly)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          Icons.visibility_rounded,
                          size: 13,
                          color: AppTheme.warningAmber,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Metadata footer
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            connection.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        _CardMenuButton(
                          onConnect: onConnect,
                          onEdit: onEdit,
                          onDuplicate: onDuplicate,
                          onDelete: onDelete,
                        ),
                      ],
                    ),
                    Text(
                      connection.displayTarget,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const Spacer(),
                    Text(
                      '${connection.group} • ${_formatLastConnected(connection.lastConnectedAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionListTile extends StatelessWidget {
  const _ConnectionListTile({
    required this.connection,
    required this.onConnect,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
  });

  final SavedConnection connection;
  final VoidCallback onConnect;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final badgeColor = _modeColor(connection.mode);
    final thumbFile = connection.thumbnailPath != null
        ? File(connection.thumbnailPath!)
        : null;
    final hasThumb = thumbFile != null && thumbFile.existsSync();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onConnect,
        contentPadding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 72,
            height: 52,
            child: hasThumb
                ? Image.file(thumbFile, fit: BoxFit.cover)
                : _PreviewPlaceholder(mode: connection.mode, compact: true),
          ),
        ),
        title: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                connection.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                connection.mode.shortBadge,
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          '${connection.displayTarget}\n${connection.group} • ${_formatLastConnected(connection.lastConnectedAt)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: 'Thông tin & chỉnh sửa',
              visualDensity: VisualDensity.compact,
              icon: const Icon(
                Icons.info_rounded,
                color: AppTheme.primaryBlue,
                size: 24,
              ),
              onPressed: onEdit,
            ),
            _CardMenuButton(
              onConnect: onConnect,
              onEdit: onEdit,
              onDuplicate: onDuplicate,
              onDelete: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewPlaceholder extends StatelessWidget {
  const _PreviewPlaceholder({required this.mode, this.compact = false});

  final ConnectionMode mode;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = switch (mode) {
      ConnectionMode.direct => const <Color>[
          Color(0xFF153463),
          Color(0xFF1D74D8),
        ],
      ConnectionMode.relay => const <Color>[
          Color(0xFF2B1C5A),
          Color(0xFF6B46E5),
        ],
      ConnectionMode.demo => const <Color>[
          Color(0xFF0E3F39),
          Color(0xFF129477),
        ],
    };
    final icon = switch (mode) {
      ConnectionMode.direct => Icons.desktop_windows_rounded,
      ConnectionMode.relay => Icons.cloud_sync_rounded,
      ConnectionMode.demo => Icons.science_rounded,
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Center(
        child: Icon(
          icon,
          size: compact ? 24 : 38,
          color: Colors.white.withValues(alpha: 0.85),
        ),
      ),
    );
  }
}

class _CardMenuButton extends StatelessWidget {
  const _CardMenuButton({
    required this.onConnect,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
  });

  final VoidCallback onConnect;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      iconSize: 20,
      onSelected: (value) {
        switch (value) {
          case 'connect':
            onConnect();
          case 'edit':
            onEdit();
          case 'duplicate':
            onDuplicate();
          case 'delete':
            onDelete();
        }
      },
      itemBuilder: (context) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'connect',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.play_arrow_rounded),
            title: Text('Kết nối ngay'),
          ),
        ),
        PopupMenuItem<String>(
          value: 'edit',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.edit_outlined),
            title: Text('Chỉnh sửa'),
          ),
        ),
        PopupMenuItem<String>(
          value: 'duplicate',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.copy_outlined),
            title: Text('Nhân bản'),
          ),
        ),
        PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'delete',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_outline, color: Colors.redAccent),
            title: Text('Xóa', style: TextStyle(color: Colors.redAccent)),
          ),
        ),
      ],
    );
  }
}
