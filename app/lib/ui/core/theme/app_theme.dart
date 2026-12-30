import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Status colours Material's [ColorScheme] has no slot for.
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({required this.good, required this.slow});

  final Color good;
  final Color slow;

  static StatusColors of(BuildContext context) =>
      Theme.of(context).extension<StatusColors>()!;

  @override
  StatusColors copyWith({Color? good, Color? slow}) =>
      StatusColors(good: good ?? this.good, slow: slow ?? this.slow);

  @override
  StatusColors lerp(StatusColors? other, double t) => StatusColors(
        good: Color.lerp(good, other?.good, t)!,
        slow: Color.lerp(slow, other?.slow, t)!,
      );
}

/// HP Viewer's look, built from the blues of the Hopphat logo.
abstract final class AppTheme {
  static const String fontFamily = 'Be Vietnam Pro';

  /// Corner radii: a computer screen, a pressable control, a sheet.
  static const double screenRadius = 18;
  static const double controlRadius = 14;
  static const double sheetRadius = 28;

  static const ColorScheme _light = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF1159ED),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFDDE8FF),
    onPrimaryContainer: Color(0xFF0225B3),
    secondary: Color(0xFF0E7FB6),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFDDE8FF),
    onSecondaryContainer: Color(0xFF0225B3),
    tertiary: Color(0xFF15A0E8),
    onTertiary: Color(0xFF00263B),
    error: Color(0xFFC62A40),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFE3E6),
    onErrorContainer: Color(0xFF7E1021),
    surface: Color(0xFFF3F6FC),
    onSurface: Color(0xFF0C1B3D),
    onSurfaceVariant: Color(0xFF55658A),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFFFFFFF),
    surfaceContainerHigh: Color(0xFFE9EFF9),
    surfaceContainerHighest: Color(0xFFDFE7F4),
    outline: Color(0xFF8493B2),
    outlineVariant: Color(0xFFD5DEED),
    inverseSurface: Color(0xFF14213F),
    onInverseSurface: Color(0xFFF3F6FC),
    inversePrimary: Color(0xFF9DBDFF),
  );

  static const ColorScheme _dark = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF8DB2FF),
    onPrimary: Color(0xFF00194F),
    primaryContainer: Color(0xFF16356F),
    onPrimaryContainer: Color(0xFFD9E5FF),
    secondary: Color(0xFF6CC6F5),
    onSecondary: Color(0xFF00324B),
    secondaryContainer: Color(0xFF16356F),
    onSecondaryContainer: Color(0xFFD9E5FF),
    tertiary: Color(0xFF3DB8F5),
    onTertiary: Color(0xFF00263B),
    error: Color(0xFFFF8E9B),
    onError: Color(0xFF560511),
    errorContainer: Color(0xFF5A1722),
    onErrorContainer: Color(0xFFFFDADD),
    surface: Color(0xFF070F22),
    onSurface: Color(0xFFEAF1FF),
    onSurfaceVariant: Color(0xFF9CADCC),
    surfaceContainerLowest: Color(0xFF040A18),
    surfaceContainerLow: Color(0xFF0E1931),
    surfaceContainer: Color(0xFF101C38),
    surfaceContainerHigh: Color(0xFF182747),
    surfaceContainerHighest: Color(0xFF213257),
    outline: Color(0xFF6C7EA3),
    outlineVariant: Color(0xFF25355A),
    inverseSurface: Color(0xFFE1EAFB),
    onInverseSurface: Color(0xFF14213F),
    inversePrimary: Color(0xFF1159ED),
  );

  static final ThemeData light = _build(
    _light,
    filled: _light.primary,
    status: const StatusColors(
      good: Color(0xFF0B8A55),
      slow: Color(0xFFB26A00),
    ),
  );

  static final ThemeData dark = _build(
    _dark,
    filled: const Color(0xFF2A6BF2),
    status: const StatusColors(
      good: Color(0xFF45D597),
      slow: Color(0xFFFFB84D),
    ),
  );

  /// Status and navigation bar icons that suit [brightness], drawn over the
  /// app's own background.
  static SystemUiOverlayStyle systemBars(Brightness brightness) {
    final icons =
        brightness == Brightness.dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: brightness,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static TextTheme _text(ColorScheme c) {
    TextStyle style(
      double size,
      FontWeight weight, {
      double height = 1.4,
      double spacing = 0,
      Color? color,
    }) =>
        TextStyle(
          fontFamily: fontFamily,
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: spacing,
          color: color ?? c.onSurface,
        );
    return TextTheme(
      headlineMedium: style(28, FontWeight.w700, height: 1.25, spacing: -0.5),
      headlineSmall: style(23, FontWeight.w700, height: 1.3, spacing: -0.3),
      titleLarge: style(20, FontWeight.w600, height: 1.3, spacing: -0.2),
      titleMedium: style(16, FontWeight.w600),
      titleSmall: style(14, FontWeight.w600),
      bodyLarge: style(16, FontWeight.w400, height: 1.5),
      bodyMedium: style(14.5, FontWeight.w400, height: 1.5),
      bodySmall: style(13, FontWeight.w400, color: c.onSurfaceVariant),
      labelLarge: style(15, FontWeight.w600, height: 1.25),
      labelMedium: style(13, FontWeight.w500, height: 1.25),
      labelSmall: style(11.5, FontWeight.w500, height: 1.25),
    );
  }

  static ThemeData _build(
    ColorScheme c, {
    required Color filled,
    required StatusColors status,
  }) {
    final text = _text(c);
    final control = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(controlRadius),
    );
    const buttonPadding = EdgeInsets.symmetric(horizontal: 20);
    const buttonSize = Size(48, 50);

    OutlineInputBorder field(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: c,
      fontFamily: fontFamily,
      textTheme: text,
      scaffoldBackgroundColor: c.surface,
      splashFactory: InkSparkle.splashFactory,
      extensions: <ThemeExtension<dynamic>>[status],
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
        systemOverlayStyle: systemBars(c.brightness),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: filled,
          foregroundColor: Colors.white,
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: control,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.onSurface,
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: control,
          side: BorderSide(color: c.outlineVariant),
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.primary,
          minimumSize: const Size(48, 48),
          shape: control,
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: c.onSurface,
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: c.brightness == Brightness.light
            ? c.surfaceContainerLowest
            : c.surfaceContainer,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        hintStyle: text.bodyLarge?.copyWith(color: c.onSurfaceVariant),
        helperStyle: text.bodySmall,
        helperMaxLines: 3,
        errorMaxLines: 3,
        enabledBorder: field(c.outlineVariant),
        focusedBorder: field(c.primary, 2),
        errorBorder: field(c.error),
        focusedErrorBorder: field(c.error, 2),
        border: field(c.outlineVariant),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor:
            c.brightness == Brightness.light ? c.surface : c.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.outlineVariant,
        constraints: const BoxConstraints(maxWidth: 560),
        shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(sheetRadius)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        textStyle: text.bodyMedium,
        shape: control,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.inverseSurface,
        contentTextStyle:
            text.bodyMedium?.copyWith(color: c.onInverseSurface),
        shape: control,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll<TextStyle?>(text.labelMedium),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 46)),
          padding: const WidgetStatePropertyAll<EdgeInsets>(
            EdgeInsets.symmetric(horizontal: 6),
          ),
          side: WidgetStatePropertyAll<BorderSide>(
            BorderSide(color: c.outlineVariant),
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(control),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: c.primaryContainer,
        side: BorderSide(color: c.outlineVariant),
        labelStyle: text.labelMedium,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      listTileTheme: ListTileThemeData(
        titleTextStyle: text.titleSmall?.copyWith(fontSize: 15),
        subtitleTextStyle: text.bodySmall,
        iconColor: c.onSurfaceVariant,
      ),
      dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.primary,
        linearTrackColor: c.outlineVariant,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: c.primary,
        inactiveTrackColor: c.outlineVariant,
        thumbColor: c.primary,
      ),
    );
  }
}
