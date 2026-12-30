import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/repositories/connection_repository.dart';
import 'data/services/storage_service.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/address_book/view_models/address_book_view_model.dart';
import 'ui/features/address_book/views/address_book_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      <String>['Be Vietnam Pro'],
      await rootBundle.loadString('assets/fonts/OFL.txt'),
    );
  });
  // Draw behind the status and navigation bars on every Android version.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  runApp(const RvncViewerApp());
}

class RvncViewerApp extends StatefulWidget {
  const RvncViewerApp({super.key, this.repository});

  final ConnectionRepository? repository;

  @override
  State<RvncViewerApp> createState() => _RvncViewerAppState();
}

class _RvncViewerAppState extends State<RvncViewerApp> {
  late final ConnectionRepository _repository;
  late final AddressBookViewModel _addressBookViewModel;

  @override
  void initState() {
    super.initState();
    _repository =
        widget.repository ?? ConnectionRepository(storageService: StorageService());
    _addressBookViewModel = AddressBookViewModel(repository: _repository);
    unawaited(_addressBookViewModel.load());
  }

  @override
  void dispose() {
    _addressBookViewModel.dispose();
    super.dispose();
  }

  ThemeMode _resolveThemeMode(int idx) => switch (idx) {
        1 => ThemeMode.light,
        2 => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _addressBookViewModel,
      builder: (context, _) {
        return MaterialApp(
          title: 'HP Viewer',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode:
              _resolveThemeMode(_addressBookViewModel.settings.themeModeIndex),
          home: AddressBookScreen(
            viewModel: _addressBookViewModel,
            repository: _repository,
          ),
        );
      },
    );
  }
}
