import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../domain/connection_address.dart';
import '../../../../domain/models/connection_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../settings/views/settings_screen.dart';
import '../../viewer/views/viewer_screen.dart';
import '../view_models/address_book_view_model.dart';
import 'connection_editor_sheet.dart';
import 'lan_scan_sheet.dart';
import 'widgets/computer_tiles.dart';

/// Home: one box to search or type an address, the computer used last, and
/// every saved computer.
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
  static const double _wideFrom = 760;
  static const double _maxWidth = 1240;

  final TextEditingController _search = TextEditingController();

  AddressBookViewModel get _vm => widget.viewModel;

  late final ComputerActions _actions = ComputerActions(
    connect: _connect,
    edit: (c) => unawaited(_edit(c)),
    duplicate: (c) => unawaited(_vm.duplicateConnection(c)),
    delete: (c) => unawaited(_confirmDelete(c)),
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // ===== Actions =====

  Future<void> _connect(SavedConnection connection) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final needsRelay = connection.mode == ConnectionMode.relay &&
        connection.relayServerUrl.isEmpty &&
        _vm.settings.defaultRelayUrl.isEmpty;
    if (needsRelay) {
      // The code alone is not enough. Ask for the rest right away.
      await _edit(connection, isNew: true);
      return;
    }

    final result = await Navigator.of(context).push<ViewerExit>(
      PageRouteBuilder<ViewerExit>(
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => ViewerScreen(
          connection: connection,
          repository: widget.repository,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    if (!mounted) return;
    if (result == ViewerExit.edit) {
      final saved = widget.repository.findById(connection.id);
      await _edit(saved ?? connection, isNew: saved == null);
    } else if (_search.text.isNotEmpty) {
      _clearSearch();
    }
  }

  void _clearSearch() {
    _search.clear();
    _vm.setSearchQuery('');
  }

  Future<void> _connectTo(ConnectionAddress address, {String name = ''}) =>
      _connect(_vm.connectionFor(address, name: name));

  void _submitSearch() {
    final address = _vm.typedAddress;
    final matches = _vm.filteredConnections;
    if (matches.length == 1) {
      unawaited(_connect(matches.single));
    } else if (address != null) {
      unawaited(_connectTo(address));
    }
  }

  Future<void> _edit(SavedConnection? connection, {bool isNew = false}) async {
    final result = await showConnectionEditor(
      context,
      newId: AddressBookViewModel.newId(),
      settings: _vm.settings,
      groups: _vm.groups.skip(1).toList(),
      existing: connection,
      isNew: isNew,
    );
    if (result == null) return;
    await _vm.saveConnection(result.connection);
    if (!mounted) return;
    if (_search.text.isNotEmpty) _clearSearch();
    if (result.connectNow) await _connect(result.connection);
  }

  Future<void> _scan() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final host = await showLanScanSheet(context, saved: _vm.allConnections);
    if (host == null || !mounted) return;
    final address = ConnectionAddress.tryParse(
      ConnectionAddress.formatHost(host.address, host.port),
    );
    if (address != null) await _connectTo(address, name: host.name);
  }

  Future<void> _confirmDelete(SavedConnection connection) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Xóa ${connection.name}?'),
        content: const Text(
          'Địa chỉ và mật khẩu đã lưu của máy này sẽ mất. '
          'Máy tính không bị ảnh hưởng.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Giữ lại'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await _vm.deleteConnection(connection.id);
  }

  void _openSettings() => unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => SettingsScreen(viewModel: _vm),
          ),
        ),
      );

  // ===== Layout =====

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final width = MediaQuery.sizeOf(context).width;
        // Large text needs more room before everything fits in one row.
        final textScale = MediaQuery.textScalerOf(context).scale(10) / 10;
        final wide = width >= _wideFrom * math.max(1, textScale);
        final gutter = wide ? 32.0 : 16.0;
        final side = ((width - _maxWidth) / 2).clamp(gutter, double.infinity);
        // Nothing but the demo and never connected: show how to begin.
        final firstRun = !_vm.isLoading &&
            _vm.mostRecent == null &&
            _vm.allConnections.every((c) => c.mode == ConnectionMode.demo);

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: <Widget>[
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: side.toDouble()),
                  sliver: SliverMainAxisGroup(
                    slivers: <Widget>[
                      SliverToBoxAdapter(child: _header(context, wide)),
                      if (!_vm.isLoading) ..._content(context, firstRun),
                      const SliverToBoxAdapter(child: SizedBox(height: 28)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: wide || firstRun ? null : _bottomBar(context),
        );
      },
    );
  }

  Widget _header(BuildContext context, bool wide) {
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const BrandMark(size: 36),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            'HP Viewer',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      ],
    );
    final settings = IconButton(
      tooltip: 'Cài đặt',
      icon: const Icon(Icons.settings_outlined),
      onPressed: _openSettings,
    );
    if (wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(0, 20, 0, 24),
        child: Row(
          children: <Widget>[
            // The search box needs the room more than the name does.
            if (MediaQuery.sizeOf(context).width < 900) ...<Widget>[
              const BrandMark(size: 36),
              const SizedBox(width: 20),
            ] else ...<Widget>[
              title,
              const SizedBox(width: 32),
            ],
            Expanded(child: _searchBox(context)),
            const SizedBox(width: 16),
            _scanButton(),
            const SizedBox(width: 10),
            _addButton(),
            const SizedBox(width: 6),
            settings,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(
        children: <Widget>[
          Row(children: <Widget>[Expanded(child: title), settings]),
          const SizedBox(height: 8),
          _searchBox(context),
        ],
      ),
    );
  }

  Widget _searchBox(BuildContext context) {
    return TextField(
      key: const ValueKey<String>('home-search'),
      controller: _search,
      onChanged: _vm.setSearchQuery,
      onSubmitted: (_) => _submitSearch(),
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.url,
      textInputAction: TextInputAction.go,
      decoration: InputDecoration(
        hintText: 'Tìm máy hoặc nhập địa chỉ IP',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _vm.searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: 'Xóa ô tìm',
                icon: const Icon(Icons.close_rounded),
                onPressed: _clearSearch,
              ),
      ),
    );
  }

  Widget _scanButton() => OutlinedButton.icon(
        onPressed: _scan,
        icon: const Icon(Icons.wifi_find_rounded),
        label: const Text('Quét Wi-Fi'),
      );

  Widget _addButton() => FilledButton.icon(
        onPressed: () => _edit(null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Thêm máy'),
      );

  Widget _bottomBar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: <Widget>[
              Expanded(child: _scanButton()),
              const SizedBox(width: 12),
              Expanded(child: _addButton()),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, bool firstRun) {
    final searching = _vm.searchQuery.trim().isNotEmpty;
    final computers = _vm.filteredConnections;
    final address = _vm.typedAddress;

    if (searching) {
      final isNew = address != null && !computers.any(address.matches);
      return <Widget>[
        if (isNew)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _ConnectToTile(
                address: address,
                onTap: () => _connectTo(address),
              ),
            ),
          ),
        if (computers.isNotEmpty)
          _computers(context, computers)
        else if (!isNew)
          SliverToBoxAdapter(child: _NoMatch(query: _vm.searchQuery.trim())),
      ];
    }

    if (firstRun) {
      final demo = _vm.allConnections.firstOrNull;
      return <Widget>[
        SliverToBoxAdapter(
          child: _Welcome(
            onScan: _scan,
            onAdd: () => _edit(null),
            onDemo: demo == null ? null : () => _connect(demo),
          ),
        ),
      ];
    }

    // The most recent computer has its own card, unless a group is chosen.
    final showRecent = _vm.selectedGroup == AddressBookViewModel.allGroups;
    final recent = showRecent ? _vm.mostRecent : null;
    final others = <SavedConnection>[
      for (final c in computers)
        if (c.id != recent?.id) c,
    ];
    return <Widget>[
      if (recent != null)
        SliverToBoxAdapter(
          child: RecentComputerCard(connection: recent, actions: _actions),
        ),
      if (others.isNotEmpty || _vm.groups.isNotEmpty) ...<Widget>[
        SliverToBoxAdapter(child: _listHeader(context, recent != null)),
        _computers(context, others),
      ],
      if (recent == null && computers.isEmpty && _vm.groups.isEmpty)
        SliverToBoxAdapter(
          child: _Welcome(onScan: _scan, onAdd: () => _edit(null)),
        ),
    ];
  }

  Widget _listHeader(BuildContext context, bool belowRecent) {
    final groups = _vm.groups;
    final isList = _vm.settings.listLayout;
    return Padding(
      padding: EdgeInsets.only(top: belowRecent ? 20 : 0, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  belowRecent ? 'Các máy khác' : 'Máy của bạn',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: isList ? 'Xem dạng lưới' : 'Xem dạng danh sách',
                icon: Icon(
                  isList ? Icons.grid_view_rounded : Icons.view_list_rounded,
                ),
                onPressed: () => _vm.updateSettings(
                  _vm.settings.copyWith(listLayout: !isList),
                ),
              ),
            ],
          ),
          if (groups.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final group in groups)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(group),
                        selected: group == _vm.selectedGroup,
                        onSelected: (_) => _vm.setSelectedGroup(group),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _computers(BuildContext context, List<SavedConnection> computers) {
    if (_vm.settings.listLayout) {
      return SliverList.separated(
        itemCount: computers.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) => ComputerRow(
          key: ValueKey<String>(computers[i].id),
          connection: computers[i],
          actions: _actions,
        ),
      );
    }
    final textHeight = MediaQuery.textScalerOf(context)
        .scale(ComputerCard.detailsHeight)
        .clamp(ComputerCard.detailsHeight, 140.0);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final width = constraints.crossAxisExtent;
        final columns = (width / 250).ceil().clamp(2, 5);
        final cell = (width - gap * (columns - 1)) / columns;
        return SliverGrid.builder(
          itemCount: computers.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: cell * 9 / 16 + textHeight,
          ),
          itemBuilder: (_, i) => ComputerCard(
            key: ValueKey<String>(computers[i].id),
            connection: computers[i],
            actions: _actions,
          ),
        );
      },
    );
  }
}

/// Offers to connect to the address typed in the search box.
class _ConnectToTile extends StatelessWidget {
  const _ConnectToTile({required this.address, required this.onTap});

  final ConnectionAddress address;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.primaryContainer,
      borderRadius: BorderRadius.circular(AppTheme.screenRadius),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.fromLTRB(18, 6, 16, 6),
        textColor: colors.onPrimaryContainer,
        iconColor: colors.onPrimaryContainer,
        title: Text('Kết nối tới ${address.label}'),
        subtitle: Text(
          address.mode == ConnectionMode.relay
              ? 'Qua Internet bằng mã Relay'
              : 'Máy sẽ được lưu lại sau khi kết nối thành công',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: colors.onPrimaryContainer),
        ),
        trailing: const Icon(Icons.arrow_forward_rounded),
      ),
    );
  }
}

class _NoMatch extends StatelessWidget {
  const _NoMatch({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Không có máy nào tên "$query"', style: text.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'Muốn kết nối máy mới, nhập đủ địa chỉ, ví dụ 192.168.1.25.',
          ),
        ],
      ),
    );
  }
}

/// Shown until the first computer is added.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.onScan, required this.onAdd, this.onDemo});

  final VoidCallback onScan;
  final VoidCallback onAdd;
  final VoidCallback? onDemo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.screenRadius),
      child: const AspectRatio(
        aspectRatio: 16 / 9,
        child: ScreenWallpaper(
          seed: 'hp',
          child: Center(
            child: Icon(
              Icons.desktop_windows_outlined,
              size: 60,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
    final steps = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Kết nối máy tính đầu tiên', style: text.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'Máy tính cần chạy sẵn một VNC Server, ví dụ RealVNC, TightVNC '
          'hoặc UltraVNC. Cùng Wi-Fi thì ứng dụng tự tìm ra máy.',
          style: text.bodyMedium,
        ),
        const SizedBox(height: 22),
        FilledButton.icon(
          onPressed: onScan,
          icon: const Icon(Icons.wifi_find_rounded),
          label: const Text('Tìm máy trong Wi-Fi'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.keyboard_rounded),
          label: const Text('Nhập địa chỉ'),
        ),
        if (onDemo != null) ...<Widget>[
          const SizedBox(height: 6),
          TextButton(
            onPressed: onDemo,
            child: const Text('Chưa có máy? Dùng thử với máy mẫu'),
          ),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 700) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[picture, const SizedBox(height: 22), steps],
          );
        }
        return Row(
          children: <Widget>[
            Expanded(child: picture),
            const SizedBox(width: 40),
            Expanded(child: steps),
          ],
        );
      },
    );
  }
}
