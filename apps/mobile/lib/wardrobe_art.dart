part of 'ui.dart';

// The server supplies immutable media IDs and guides on a 120 × 72 canvas.
class DressArt {
  DressArt(Data row)
    : id = row.n('id'),
      background = row.n('backgroundId'),
      frame = row.s('frameAsset'),
      bubble = row.s('bubbleAsset'),
      banner = row.s('bannerAsset'),
      wall = row.s('wallAsset'),
      scale = (row['bubbleScale'] as num?)?.toDouble() ?? 5 {
    style = row.item('style');
    Color swatch(String name, Color fallback) {
      final value = int.tryParse(
        style.s(name).replaceFirst('#', ''),
        radix: 16,
      );
      return value == null ? fallback : Color(value | 0xff000000);
    }

    ink = swatch('ink', const Color(0xff16456c));
    accent = swatch('accent', blue);
    tint = swatch('tint', const Color(0xffebf7ff));
    final c = (style['cut'] as List? ?? [36, 30, 84, 44])
        .cast<num>()
        .map((v) => v.toDouble())
        .toList();
    final e = (style['inset'] as List? ?? [18, 22, 22, 12])
        .cast<num>()
        .map((v) => v.toDouble())
        .toList();
    cut = Rect.fromLTRB(c[0], c[1], c[2], c[3]);
    inset = EdgeInsets.fromLTRB(e[0], e[1], e[2], e[3]);
  }
  final int id, background;
  final String frame, bubble, banner, wall;
  String get scene => wall.isEmpty ? banner : wall;
  final double scale;
  late final Data style;
  late final Color ink, accent, tint;
  late final Rect cut;
  late final EdgeInsets inset;

  late final AvatarFrameMetadata frameMetadata =
      AvatarFrameMetadata.fromStyle(style, frameId: id.toString());

  Color surface(BuildContext context) => context.dark
      ? Color.alphaBlend(accent.withValues(alpha: .30), context.canvas)
      : tint;
  Color active(BuildContext context) =>
      context.dark ? Color.lerp(accent, white, .54)! : accent;
}

extension WardrobeArt on Client {
  DressArt? dress(int id) {
    final row = artwork[id];
    return row == null ? null : DressArt(row);
  }
}

class DressBubble extends StatelessWidget {
  const DressBubble(
    this.art, {
    super.key,
    required this.child,
    this.outgoing = true,
  });
  final DressArt art;
  final bool outgoing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final edge = art.inset;
    final background = ContentImage(
      art.bubble,
      scale: art.scale,
      placeholder: DecoratedBox(
        decoration: BoxDecoration(
          color: art.tint,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      centerSlice: art.cut,
      fit: BoxFit.fill,
      excludeFromSemantics: true,
      filterQuality: FilterQuality.medium,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: (121 - art.cut.width).clamp(96, 121),
        minHeight: (73 - art.cut.height).clamp(65, 73),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: outgoing
                ? background
                : Transform.flip(flipX: true, child: background),
          ),
          Padding(
            padding: outgoing
                ? edge
                : EdgeInsets.fromLTRB(
                    edge.right,
                    edge.top,
                    edge.left,
                    edge.bottom,
                  ),
            child: Align(widthFactor: 1, heightFactor: 1, child: child),
          ),
        ],
      ),
    );
  }
}
