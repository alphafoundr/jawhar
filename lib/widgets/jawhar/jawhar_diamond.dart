import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// The Jawhar mark: eight facets of a cut stone.
class JawharDiamond extends StatelessWidget {
  final JawharColors colors;
  final double width;

  const JawharDiamond({super.key, required this.colors, required this.width});

  static const double _ratio = 53.5 / 65.2;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(width, width * _ratio),
      painter: _DiamondPainter(colors),
    ),
  );
}

class _DiamondPainter extends CustomPainter {
  final JawharColors colors;

  const _DiamondPainter(this.colors);

  static const _left = Offset(0, .336);
  static const _right = Offset(1, .336);
  static const _topLeft = Offset(.249, 0);
  static const _top = Offset(.5, 0);
  static const _topRight = Offset(.752, 0);
  static const _innerLeft = Offset(.298, .336);
  static const _innerRight = Offset(.696, .336);
  static const _bottom = Offset(.5, 1);

  @override
  void paint(Canvas canvas, Size size) {
    void facet(Color color, List<Offset> corners) {
      final path = Path()
        ..addPolygon([
          for (final c in corners)
            Offset(c.dx * size.width, c.dy * size.height),
        ], true);
      canvas
        ..drawPath(path, Paint()..color = color)
        // A hairline of its own colour closes the seam to the next facet.
        ..drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = size.width / 160
            ..strokeJoin = StrokeJoin.round,
        );
    }

    facet(colors.brandDiamondFacet1, const [_left, _topLeft, _innerLeft]);
    facet(colors.brandDiamondFacet2, const [_topLeft, _top, _innerLeft]);
    facet(colors.brandDiamondFacet3, const [_top, _innerLeft, _innerRight]);
    facet(colors.brandDiamondFacet4, const [_top, _topRight, _innerRight]);
    facet(colors.brandDiamondFacet5, const [_topRight, _right, _innerRight]);
    facet(colors.brandDiamondFacet6, const [_left, _innerLeft, _bottom]);
    facet(colors.brandDiamondFacet7, const [_innerLeft, _innerRight, _bottom]);
    facet(colors.brandDiamondFacet8, const [_innerRight, _right, _bottom]);
  }

  @override
  bool shouldRepaint(_DiamondPainter old) => old.colors != colors;
}
