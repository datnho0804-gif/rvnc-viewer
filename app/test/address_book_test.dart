import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rvnc_viewer/data/repositories/connection_repository.dart';
import 'package:rvnc_viewer/data/services/lan_scanner.dart';
import 'package:rvnc_viewer/data/services/storage_service.dart';
import 'package:rvnc_viewer/domain/connection_address.dart';
import 'package:rvnc_viewer/domain/models/connection_models.dart';
import 'package:rvnc_viewer/ui/features/address_book/view_models/address_book_view_model.dart';
import 'package:rvnc_viewer/ui/features/address_book/views/widgets/computer_tiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

SavedConnection _machine(
  String id, {
  String name = 'Máy',
  String host = '192.168.1.2',
  String group = 'Chung',
  DateTime? usedAt,
}) =>
    SavedConnection(
      id: id,
      name: name,
      host: host,
      group: group,
      lastConnectedAt: usedAt,
    );

void main() {
  group('ConnectionAddress', () {
    void expectDirect(String input, String host, int port) {
      final a = ConnectionAddress.tryParse(input);
      expect(a?.mode, ConnectionMode.direct, reason: input);
      expect((a?.host, a?.port), (host, port), reason: input);
    }

    test('understands the address forms of other VNC viewers', () {
      expectDirect('192.168.1.25', '192.168.1.25', 5900);
      expectDirect('  192.168.1.25  ', '192.168.1.25', 5900);
      expectDirect('192.0.2.1::80', '192.0.2.1', 80);
      expectDirect('10.0.0.5:2', '10.0.0.5', 5902);
      expectDirect('10.0.0.5:5908', '10.0.0.5', 5908);
      expectDirect('vnc://may-tinh.local:5901/', 'may-tinh.local', 5901);
      expectDirect('PC-X600', 'PC-X600', 5900);
      expectDirect('fe80::1', 'fe80::1', 5900);
      expectDirect('[fe80::1]::5901', 'fe80::1', 5901);
    });

    test('understands relay codes and the demo', () {
      for (final code in <String>['482-915-307', '482 915 307', '482915307']) {
        final a = ConnectionAddress.tryParse(code);
        expect(a?.mode, ConnectionMode.relay);
        expect(a?.relayRoomId, '482915307');
        expect(a?.label, '482-915-307');
      }
      expect(ConnectionAddress.tryParse('demo')?.mode, ConnectionMode.demo);
    });

    test('rejects what cannot be an address', () {
      for (final text in <String>[
        '',
        '192.168.1',
        '192.168.1.300',
        'phòng điều khiển',
        'may tinh',
        '10.0.0.5:99999',
        '10.0.0.5:',
      ]) {
        expect(ConnectionAddress.tryParse(text), isNull, reason: text);
      }
    });

    test('shows an address in a form it accepts again', () {
      for (final text in <String>['10.0.0.5', '10.0.0.5::80', '[fe80::1]::80']) {
        expect(ConnectionAddress.tryParse(text)?.label, text);
      }
    });
  });

  group('AddressBookViewModel', () {
    late ConnectionRepository repository;
    late AddressBookViewModel vm;

    Future<void> start(List<SavedConnection>? saved) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        if (saved != null)
          'rvnc_saved_connections_v1':
              jsonEncode(<Object>[for (final c in saved) c.toJson()]),
      });
      repository = ConnectionRepository(storageService: StorageService());
      vm = AddressBookViewModel(repository: repository);
      await vm.load();
    }

    tearDown(() => vm.dispose());

    test('starts with only the demo computer', () async {
      await start(null);
      expect(vm.allConnections.single.mode, ConnectionMode.demo);
      expect(vm.mostRecent, isNull);
      expect(vm.groups, isEmpty);
    });

    test('lists the last used first and filters by text and group', () async {
      final now = DateTime.now();
      await start(<SavedConnection>[
        _machine('a', name: 'Trạm bơm', group: 'Nhà máy'),
        _machine(
          'b',
          name: 'Lò hơi',
          group: 'Nhà máy',
          usedAt: now.subtract(const Duration(days: 2)),
        ),
        _machine('c', name: 'Ở nhà', group: 'Riêng', usedAt: now),
      ]);
      List<String> ids() =>
          <String>[for (final c in vm.filteredConnections) c.id];

      expect(ids(), <String>['c', 'b', 'a']);
      expect(vm.mostRecent?.id, 'c');
      expect(vm.groups, <String>['Tất cả', 'Nhà máy', 'Riêng']);

      vm.setSelectedGroup('Nhà máy');
      expect(ids(), <String>['b', 'a']);
      vm.setSearchQuery('bơm');
      expect(ids(), <String>['a']);
    });

    test('drops the group filter when its last computer is deleted', () async {
      await start(<SavedConnection>[
        _machine('a', group: 'Nhà máy'),
        _machine('b', group: 'Riêng'),
      ]);
      vm.setSelectedGroup('Riêng');
      await vm.deleteConnection('b');
      expect(vm.selectedGroup, AddressBookViewModel.allGroups);
      expect(vm.filteredConnections.single.id, 'a');
    });

    test('typing a known address finds the saved computer', () async {
      await start(<SavedConnection>[_machine('a', host: '10.0.0.5')]);
      final known = ConnectionAddress.tryParse('10.0.0.5::5900')!;
      expect(vm.connectionFor(known).id, 'a');

      final other = vm.connectionFor(ConnectionAddress.tryParse('10.0.0.6')!);
      expect(other.name, '10.0.0.6');
      // Only a successful connection saves it.
      expect(vm.allConnections, hasLength(1));
    });

    test('shows what a session changes in the repository', () async {
      await start(<SavedConnection>[_machine('a')]);
      var notified = 0;
      vm.addListener(() => notified++);
      await repository.markConnected('a');
      expect(notified, 1);
      expect(vm.mostRecent?.id, 'a');
    });
  });

  test('settings from 1.0.2 load without the example relay address', () {
    final s = AppSettings.fromJson(<String, dynamic>{
      'defaultRelayUrl': 'wss://relay.example.com/ws',
      'touchpadSensitivity': 2,
    });
    expect(s.defaultRelayUrl, isEmpty);
    expect(s.touchpadSensitivity, 2.0);
    expect(s.listLayout, isFalse);
  });

  test('says when a computer was last used', () {
    final now = DateTime(2026, 3, 10, 9, 30);
    String at(DateTime t) => formatLastUsed(t, now: now);
    expect(at(DateTime(2026, 3, 10, 9, 29, 40)), 'Vừa dùng xong');
    expect(at(DateTime(2026, 3, 10, 9, 5)), '25 phút trước');
    expect(at(DateTime(2026, 3, 10, 6)), '3 giờ trước');
    expect(at(DateTime(2026, 3, 9, 20)), 'Hôm qua');
    expect(at(DateTime(2026, 3, 6, 20)), '4 ngày trước');
    expect(at(DateTime(2026, 1, 2)), '2/1');
    expect(at(DateTime(2025, 12, 31)), '31/12/2025');
  });

  test('scans private networks only', () {
    expect(LanScanner.isPrivate(<int>[192, 168, 1, 5]), isTrue);
    expect(LanScanner.isPrivate(<int>[172, 20, 1, 5]), isTrue);
    expect(LanScanner.isPrivate(<int>[172, 32, 1, 5]), isFalse);
    expect(LanScanner.isPrivate(<int>[8, 8, 8, 8]), isFalse);
  });

  test('scanning finds VNC servers and does not bother them again', () async {
    var visits = 0;
    final vnc = await ServerSocket.bind('127.0.0.77', 0);
    vnc.listen((socket) {
      visits++;
      socket.add(ascii.encode('RFB 003.008\n'));
    });
    // Something else on the same port must not be listed.
    final web = await ServerSocket.bind('127.0.0.88', vnc.port);
    web.listen((socket) => socket.add(ascii.encode('HTTP/1.1 400\r\n')));

    for (var round = 0; round < 2; round++) {
      final found = <String>[];
      var progress = 0.0;
      await LanScanner(ports: <int>[vnc.port]).scan(
        prefixes: <String>['127.0.0'],
        onFound: (host) => found.add('${host.address}:${host.port}'),
        onProgress: (p) => progress = p,
      );
      expect(found, <String>['127.0.0.77:${vnc.port}']);
      expect(progress, 1);
    }
    expect(visits, 1);
    await vnc.close();
    await web.close();
  }, testOn: 'linux');
}
