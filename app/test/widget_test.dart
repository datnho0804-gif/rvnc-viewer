import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rvnc_viewer/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'AddressBook supports original-style quick new connection dialog, layout toggle, and settings',
    (WidgetTester tester) async {
      await tester.pumpWidget(const RvncViewerApp());
      await tester.pumpAndSettle();

      // Header & default Demo card visible
      expect(find.text('HP Viewer'), findsOneWidget);
      expect(find.text('Máy tính mô phỏng (Demo RFB)'), findsOneWidget);

      // Tap green "+" FAB -> opens original-style 2-field "Kết nối mới" dialog
      await tester.tap(find.byTooltip('Kết nối mới'));
      await tester.pumpAndSettle();
      expect(find.text('Kết nối mới'), findsOneWidget);

      // Enter RealVNC-style double-colon address & Name, uncheck immediate connect, tap TẠO
      await tester.enterText(
        find.widgetWithText(TextField, '192.0.2.1::80'),
        '192.168.10.55::5901',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Máy tính của tôi'),
        'X600',
      );
      await tester.tap(find.text('Kết nối ngay sau khi tạo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TẠO'));
      await tester.pumpAndSettle();

      // Verify X600 appears in Address Book with double-colon display target
      expect(find.text('X600'), findsOneWidget);
      expect(find.textContaining('192.168.10.55::5901'), findsOneWidget);

      // Tap info (i) button to open full editor sheet
      await tester.tap(find.byTooltip('Thông tin & chỉnh sửa').first);
      await tester.pumpAndSettle();
      expect(find.text('Chỉnh sửa kết nối'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();

      // Toggle layout to grid view and verify X600 remains visible
      await tester.tap(find.byTooltip('Xem dạng lưới'));
      await tester.pumpAndSettle();
      expect(find.text('X600'), findsOneWidget);

      // Open Settings & Relay guide screen
      await tester.tap(find.byTooltip('Cài đặt & Hướng dẫn Relay'));
      await tester.pumpAndSettle();
      expect(find.text('Cài đặt & Hướng dẫn Relay'), findsOneWidget);
      expect(
        find.text('Hướng dẫn điều khiển qua Internet (Relay)'),
        findsOneWidget,
      );
    },
  );
}
