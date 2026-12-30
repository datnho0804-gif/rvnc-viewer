import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rvnc_viewer/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('AddressBook renders seeded cards, filters, and adds a new machine',
      (WidgetTester tester) async {
    await tester.pumpWidget(const RvncViewerApp());
    await tester.pumpAndSettle();

    // Header & default Demo card visible
    expect(find.text('RVNC Viewer'), findsOneWidget);
    expect(find.text('Máy tính mô phỏng (Demo RFB)'), findsOneWidget);
    expect(find.text('Thêm máy'), findsOneWidget);

    // Open "Thêm máy" editor sheet
    await tester.tap(find.text('Thêm máy'));
    await tester.pumpAndSettle();
    expect(find.text('Thêm máy tính mới'), findsOneWidget);

    // Fill name & IP address and save
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Tên gợi nhớ'),
      'Máy X600 Kiểm Tra',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Địa chỉ IP / Hostname *'),
      '192.168.10.55',
    );
    final sheetScrollable = find
        .descendant(
          of: find.byType(ListView).last,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Lưu vào Sổ địa chỉ'),
      250,
      scrollable: sheetScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu vào Sổ địa chỉ'));
    await tester.pumpAndSettle();

    // Verify new machine appears in Address Book
    expect(find.text('Máy X600 Kiểm Tra'), findsOneWidget);

    // Toggle layout to list view and verify item remains visible
    await tester.tap(find.byTooltip('Xem dạng danh sách'));
    await tester.pumpAndSettle();
    expect(find.text('Máy X600 Kiểm Tra'), findsOneWidget);

    // Open Settings & Relay guide screen
    await tester.tap(find.byTooltip('Cài đặt & Hướng dẫn Relay'));
    await tester.pumpAndSettle();
    expect(find.text('Cài đặt & Hướng dẫn Relay'), findsOneWidget);
    expect(find.text('Hướng dẫn điều khiển qua Internet (Relay)'), findsOneWidget);
  });
}
