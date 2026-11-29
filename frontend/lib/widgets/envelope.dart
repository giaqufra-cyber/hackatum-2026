import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Notes and messages on a tree look like the envelopes pinned to its 3D
/// model (backend envelopes.py): cream paper for notes, red for personal
/// messages, green for what the tree itself posted
/// messages, kept simple and flat. Closed, they show who they are from;
/// opened, the letter slides out of its envelope.

/// Colours of an envelope (the same as on the 3D tree).
class _Paper {
  const _Paper(this.paper, this.shade, this.flap, this.seal, this.ink);
  final Color paper, shade, flap, seal, ink;

  static const cream = _Paper(
    Color(0xFFF6EBD3),
    Color(0xFFE2D3B0),
    Color(0xFFEDDFBE),
    Color(0xFFC0392B),
    Color(0xFF5B4A2E),
  );
  static const red = _Paper(
    Color(0xFFD64545),
    Color(0xFFA83232),
    Color(0xFFE8685E),
    Color(0xFFF2C14E),
    Colors.white,
  );

  static const green = _Paper(
    Color(0xFF5E9E5A),
    Color(0xFF3F7A3D),
    Color(0xFF7BB873),
    Color(0xFFF6EBD3),
    Colors.white,
  );

  static _Paper of(EnvelopeKind kind) => switch (kind) {
    EnvelopeKind.note => cream,
    EnvelopeKind.personal => red,
    EnvelopeKind.tree => green,
  };
}

/// Who an envelope is from: a neighbour's note for everyone (cream), a
/// personal message (red), or the tree itself (green).
enum EnvelopeKind { note, personal, tree }

/// A small closed envelope, as an icon.
class EnvelopeIcon extends StatelessWidget {
  const EnvelopeIcon({
    super.key,
    this.size = 28,
    this.kind = EnvelopeKind.note,
  });

  /// Width; it is about 0.7 of that high.
  final double size;
  final EnvelopeKind kind;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size, size * 0.7),
    painter: _EnvelopePainter(_Paper.of(kind), seal: size * 0.14),
  );
}

/// A flat envelope: the paper, the flap as two lines down to the middle and
/// a round seal on its tip.
class _EnvelopePainter extends CustomPainter {
  _EnvelopePainter(this.colors, {required this.seal, this.flapDepth = 0.55});

  final _Paper colors;
  final double seal;

  /// How far down the flap reaches, as a share of the height.
  final double flapDepth;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final body = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(math.min(w, h) * 0.1),
    );
    canvas.drawRRect(body, Paint()..color = colors.paper);
    final tip = Offset(w / 2, h * flapDepth);
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.02, h * 0.04)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(w * 0.98, h * 0.04),
      Paint()
        ..color = colors.shade
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, w / 45)
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    if (seal > 0) canvas.drawCircle(tip, seal, Paint()..color = colors.seal);
  }

  @override
  bool shouldRepaint(_EnvelopePainter old) =>
      old.colors != colors || old.seal != seal || old.flapDepth != flapDepth;
}

/// A closed note or message in a list: an envelope with who it is from on
/// it. Personal ones are red ("only for you"), the tree's own green.
class ClosedEnvelope extends StatelessWidget {
  const ClosedEnvelope({
    super.key,
    required this.title,
    required this.subtitle,
    this.kind = EnvelopeKind.note,
    this.onTap,
    this.trailing,
  });

  /// Written on the envelope, e.g. "From Bob".
  final String title;
  final String subtitle;
  final EnvelopeKind kind;

  /// Null: it can't be opened (now).
  final VoidCallback? onTap;

  /// E.g. a pin, top right.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = _Paper.of(kind);
    return Opacity(
      opacity: onTap == null ? 0.75 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 2.8,
            child: CustomPaint(
              painter: _EnvelopePainter(colors, seal: 9, flapDepth: 0.5),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
                child: Stack(
                  children: [
                    if (trailing != null)
                      Positioned(top: 0, right: 0, child: trailing!),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (kind != EnvelopeKind.note)
                            Text(
                              kind == EnvelopeKind.personal
                                  ? 'ONLY FOR YOU'
                                  : 'FROM YOUR TREE',
                              style: TextStyle(
                                color: colors.ink.withValues(alpha: 0.85),
                                fontSize: 11,
                                letterSpacing: 1.2,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.ink.withValues(alpha: 0.8),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A letter: plain paper with the text, signed by [from].
class PaperNote extends StatelessWidget {
  const PaperNote({super.key, required this.text, this.from, this.when});

  final String text;
  final String? from;

  /// E.g. "2 h ago", top right.
  final String? when;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF2B2F2A);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE6DCC6)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (when != null)
            Text(
              when!,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                color: ink.withValues(alpha: 0.55),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            text,
            style: const TextStyle(fontSize: 17, height: 1.45, color: ink),
          ),
          if (from != null) ...[
            const SizedBox(height: 10),
            Text(
              '– $from',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens a letter: the paper rises out of its envelope (cream, red or
/// green, by [kind]).
/// [footer] goes under it, e.g. what happens now that it is read.
Future<void> showLetter(
  BuildContext context, {
  required String text,
  String? from,
  String? when,
  EnvelopeKind kind = EnvelopeKind.note,
  String? footer,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (ctx) => Dialog(
    backgroundColor: Colors.transparent,
    elevation: 0,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: _Letter(
      text: text,
      from: from,
      when: when,
      kind: kind,
      footer: footer,
      onClose: () => Navigator.pop(ctx),
    ),
  ),
);

class _Letter extends StatelessWidget {
  const _Letter({
    required this.text,
    required this.from,
    required this.when,
    required this.kind,
    required this.footer,
    required this.onClose,
  });

  final String text;
  final String? from;
  final String? when;
  final EnvelopeKind kind;
  final String? footer;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The paper slides up out of the envelope below it
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 650),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Transform.translate(
                offset: Offset(0, 90 * (1 - t)),
                child: Opacity(
                  opacity: (t * 1.6).clamp(0.0, 1.0),
                  child: child,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: PaperNote(text: text, from: from, when: when),
              ),
            ),
            // The opened envelope's pocket
            Transform.translate(
              offset: const Offset(0, -18),
              child: SizedBox(
                width: double.infinity,
                height: 70,
                child: CustomPaint(painter: _PocketPainter(_Paper.of(kind))),
              ),
            ),
            if (footer != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: RatschColors.card,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  footer!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: RatschColors.muted),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onClose,
              style: FilledButton.styleFrom(
                backgroundColor: RatschColors.forest,
                minimumSize: const Size(140, 46),
                shape: const StadiumBorder(),
              ),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The front of an opened envelope: the pocket the letter came out of.
class _PocketPainter extends CustomPainter {
  _PocketPainter(this.colors);
  final _Paper colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final pocket = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.5, h * 0.55)
      ..lineTo(w, 0)
      ..lineTo(w, h - 6)
      ..quadraticBezierTo(w, h, w - 6, h)
      ..lineTo(6, h)
      ..quadraticBezierTo(0, h, 0, h - 6)
      ..close();
    canvas.drawPath(pocket, Paint()..color = colors.paper);
  }

  @override
  bool shouldRepaint(_PocketPainter old) => old.colors != colors;
}
