import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rvnc_viewer/domain/models/connection_models.dart';
import 'package:rvnc_viewer/main.dart';
import 'package:rvnc_viewer/ui/features/settings/views/settings_screen.dart';
import 'package:rvnc_viewer/ui/features/viewer/views/widgets/key_panel.dart';
import 'package:rvnc_viewer/ui/features/viewer/views/widgets/remote_view.dart';
import 'package:rvnc_viewer/ui/features/viewer/views/widgets/touchpad.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Key _searchKey = ValueKey<String>('home-search');

void _useScreen(WidgetTester tester, Size size, {double textScale = 1}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

void _save(List<SavedConnection> computers) {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'flutter.rvnc_saved_connections_v1':
        jsonEncode(<Object>[for (final c in computers) c.toJson()]),
  });
}

Future<void> _start(WidgetTester tester) async {
  await tester.pumpWidget(const RvncViewerApp());
  await tester.pumpAndSettle();
}

/// Lets real sockets and isolates work until [finder] finds something.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(finder, findsWidgets);
}

final List<SavedConnection> _computers = <SavedConnection>[
  SavedConnection(
    id: 'a',
    name: 'Trạm khí nén số 2, máy nén trục vít có tên rất dài',
    group: 'Nhà máy',
    host: '192.168.10.21',
    port: 5901,
    viewOnly: true,
    lastConnectedAt: DateTime.now(),
  ),
  const SavedConnection(
    id: 'b',
    name: 'Máy ở nhà',
    group: 'Riêng',
    host: '192.168.31.5',
  ),
  const SavedConnection(
    id: 'c',
    name: 'Lò hơi',
    group: 'Nhà máy',
    mode: ConnectionMode.relay,
    relayRoomId: '482915307',
  ),
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('first run shows how to begin', (tester) async {
    _useScreen(tester, const Size(412, 915));
    await _start(tester);
    expect(find.text('Kết nối máy tính đầu tiên'), findsOneWidget);
    expect(find.text('Tìm máy trong Wi-Fi'), findsOneWidget);
    expect(find.text('Thêm máy'), findsNothing);
  });

  testWidgets('adds a computer with only an address', (tester) async {
    _useScreen(tester, const Size(412, 915));
    await _start(tester);
    await tester.tap(find.text('Nhập địa chỉ'));
    await tester.pumpAndSettle();

    // An unfinished address is explained, not saved.
    final address = find.byKey(const ValueKey<String>('editor-address'));
    await tester.enterText(address, '192.168.10');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Địa chỉ chưa đúng'), findsOneWidget);

    await tester.enterText(address, '192.168.10.55::5901');
    await tester.pumpAndSettle();
    expect(find.text('Kết nối trực tiếp, cổng 5901'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('editor-name')),
      'X600',
    );
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();

    expect(find.text('X600'), findsOneWidget);
    expect(find.text('192.168.10.55::5901'), findsOneWidget);
    expect(find.text('Thêm máy'), findsOneWidget);
  });

  testWidgets('one box searches and offers to connect', (tester) async {
    _useScreen(tester, const Size(412, 915));
    _save(_computers);
    await _start(tester);

    await tester.enterText(find.byKey(_searchKey), 'nhà');
    await tester.pumpAndSettle();
    expect(find.text('Máy ở nhà'), findsOneWidget);
    expect(find.text('Lò hơi'), findsOneWidget); // its group matches

    await tester.enterText(find.byKey(_searchKey), '10.0.0.7:1');
    await tester.pumpAndSettle();
    expect(find.text('Kết nối tới 10.0.0.7::5901'), findsOneWidget);

    await tester.enterText(find.byKey(_searchKey), 'không có đâu');
    await tester.pumpAndSettle();
    expect(find.textContaining('Không có máy nào tên'), findsOneWidget);
  });

  testWidgets('a relay code without a relay address asks for it',
      (tester) async {
    _useScreen(tester, const Size(412, 915));
    _save(_computers);
    await _start(tester);
    await tester.enterText(find.byKey(_searchKey), '111-222-333');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kết nối tới 111-222-333'));
    await tester.pumpAndSettle();
    expect(find.text('Máy chủ Relay'), findsOneWidget);
  });

  testWidgets('deleting asks first', (tester) async {
    _useScreen(tester, const Size(412, 915));
    _save(_computers);
    await _start(tester);
    await tester.tap(find.byTooltip('Tùy chọn cho Máy ở nhà'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa khỏi danh sách'));
    await tester.pumpAndSettle();
    expect(find.text('Xóa Máy ở nhà?'), findsOneWidget);
    await tester.tap(find.text('Xóa'));
    await tester.pumpAndSettle();
    expect(find.text('Máy ở nhà'), findsNothing);
  });

  testWidgets('settings are saved as they change', (tester) async {
    _useScreen(tester, const Size(412, 915));
    await _start(tester);
    await tester.tap(find.byTooltip('Cài đặt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tối'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(
      jsonDecode(prefs.getString('rvnc_app_settings_v1')!),
      containsPair('themeModeIndex', 2),
    );
  });

  // Text that does not fit throws, so opening every screen is the check.
  for (final (name, size, scale) in const <(String, Size, double)>[
    ('a small phone with large text', Size(340, 640), 1.5),
    ('a phone held sideways', Size(800, 360), 1.2),
    ('a tablet', Size(1280, 800), 1),
  ]) {
    testWidgets('everything fits on $name', (tester) async {
      _useScreen(tester, size, textScale: scale);
      _save(_computers);
      await _start(tester);

      final home = find.byType(CustomScrollView);
      await tester.scrollUntilVisible(
        find.byTooltip('Xem dạng danh sách'),
        100,
        scrollable:
            find.descendant(of: home, matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Xem dạng danh sách'));
      await tester.pumpAndSettle();
      await tester.drag(home, const Offset(0, 2000));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Thêm máy'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('editor-address')),
        '482-915-307',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tùy chọn khác'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tùy chọn khác'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Cài đặt'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Giấy phép mã nguồn mở'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    });
  }

  testWidgets('a session opens, switches layout and closes', (tester) async {
    _useScreen(tester, const Size(412, 915));
    await _start(tester);
    await tester.tap(find.text('Chưa có máy? Dùng thử với máy mẫu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Đang kết nối tới'), findsOneWidget);
    await _waitFor(tester, find.byType(Touchpad));

    await tester.tap(find.text('Phím tắt'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(KeyPanel), findsOneWidget);
    await tester.tap(find.text('Ctrl'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<KeyCap>(find.widgetWithText(KeyCap, 'Ctrl')).selected,
      isTrue,
    );
    await tester.tap(find.text('Phím tắt'));

    // Direct touch gives the whole screen to the picture.
    await tester.tap(find.text('Bàn di'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Touchpad), findsNothing);
    expect(tester.getSize(find.byType(RemoteView)).height, greaterThan(700));

    // Sideways, the controls move to a rail that can be hidden.
    tester.view.physicalSize = const Size(915, 412);
    await tester.pump(const Duration(milliseconds: 300));
    final before = tester.getSize(find.byType(RemoteView)).width;
    await tester.tap(find.byTooltip('Ẩn'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getSize(find.byType(RemoteView)).width, before + 60);
    await tester.tap(find.byTooltip('Hiện thanh công cụ'));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byTooltip('Thoát'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(RemoteView), findsNothing);
    expect(find.text('Máy tính dùng thử'), findsOneWidget);
  });
}
