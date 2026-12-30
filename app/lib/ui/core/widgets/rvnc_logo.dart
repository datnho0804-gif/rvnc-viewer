import 'package:material_ui/material_ui.dart';

/// Hopphat Technologies company logo badge used across HP Viewer.
class RvncLogo extends StatelessWidget {
  const RvncLogo({super.key, this.size = 40, this.wide = false});

  final double size;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final width = wide ? size * 2.1 : size;
    return Container(
      width: width,
      height: size,
      padding: EdgeInsets.all(size * 0.1),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(
          color: const Color(0xFFD6E6F7),
          width: 1,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Image.asset(
        'assets/images/hopphat_logo.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}
