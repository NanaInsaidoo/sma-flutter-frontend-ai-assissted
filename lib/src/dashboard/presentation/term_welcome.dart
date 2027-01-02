import 'dart:math' as math;

import 'package:flutter/material.dart';

class TermWelcome extends StatelessWidget {
  const TermWelcome({super.key, required this.school, required this.term});

  final String school;
  final String term;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Dialog.fullscreen(
      backgroundColor: const Color(0xff0f3b34),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const IgnorePointer(child: _Confetti()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: reducedMotion ? 1 : 0, end: 1),
                  duration: reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  curve: const Cubic(.2, 1.6, .4, 1),
                  builder: (_, value, child) => Opacity(
                    opacity: value.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: .85 + .15 * value,
                      child: child,
                    ),
                  ),
                  child: _card(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 480;
    final padding = compact ? 20.0 : 40.0;
    return Container(
      width: 520,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(padding, padding, padding, 32),
            color: const Color(0xff17534a),
            child: Column(
              children: [
                const CircleAvatar(
                  radius: 56,
                  backgroundColor: Color(0xfff2b84b),
                  child: Icon(
                    Icons.emoji_events_outlined,
                    size: 64,
                    color: Color(0xff17332e),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  school,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    color: Color(0xffcfe3de),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Welcome to\n$term!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: compact ? 34 : 44,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: padding, vertical: 32),
            child: Column(
              children: [
                const Text(
                  'Congratulations!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff1c2a27),
                  ),
                ),
                const Text(
                  'Here’s to a bright and successful term.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.5,
                    color: Color(0xff1c2a27),
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xff17534a),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 56),
                    padding: EdgeInsets.symmetric(horizontal: padding),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontFamily: 'Arial',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Go to dashboard'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Confetti extends StatelessWidget {
  const _Confetti();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(
      begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0,
      end: 1,
    ),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(seconds: 2),
    builder: (_, value, _) => CustomPaint(painter: _ConfettiPainter(value)),
  );
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter(this.progress);

  final double progress;
  static const colors = [
    Color(0xfff2b84b),
    Color(0xff4cc9f0),
    Color(0xffc77dff),
    Color(0xff7ee081),
    Color(0xffff7085),
    Colors.white,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(42);
    final paint = Paint();
    for (var i = 0; i < 70; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final delay = random.nextDouble() * .3;
      final t = Curves.easeOut.transform(
        ((progress - delay) / .7).clamp(0.0, 1.0),
      );
      final width = 6.0 + random.nextInt(6);
      final height = 11.0 + random.nextInt(12);
      final radius = random.nextBool() ? 2.0 : width / 2;
      paint.color = colors[random.nextInt(colors.length)].withValues(alpha: t);
      canvas.save();
      canvas.translate(x, y - 140 * (1 - t));
      canvas.rotate(random.nextDouble() * math.pi);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: width, height: height),
          Radius.circular(radius),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      progress != oldDelegate.progress;
}
