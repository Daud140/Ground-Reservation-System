import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/supabase_config.dart';

Future<void> showAlerts(BuildContext context) async {
  final client = SupabaseConfig.isReady ? SupabaseConfig.client : null;
  final uid = client?.auth.currentUser?.id;
  final rows = uid == null
      ? Future.value(<Map<String, dynamic>>[])
      : client!
            .from('notifications')
            .select('title,body')
            .eq('user_id', uid)
            .order('created_at')
            .limit(40);
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => Column(
      children: [
        Text('Alerts', style: Theme.of(context).textTheme.titleLarge),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: rows,
            builder: (context, s) {
              if (s.hasError) {
                return const Center(
                  child: Text('Could not load alerts. Open again to retry.'),
                );
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (s.data!.isEmpty) {
                return const Center(child: Text('No alerts yet'));
              }
              return ListView(
                children: [
                  for (final row in s.data!)
                    ListTile(
                      title: Text(row['title']),
                      subtitle: Text(row['body']),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class PlayerTour extends StatefulWidget {
  const PlayerTour({super.key, required this.targets, required this.onClose});
  final List<GlobalKey> targets;
  final VoidCallback onClose;
  @override
  State<PlayerTour> createState() => _PlayerTourState();
}

class _PlayerTourState extends State<PlayerTour> {
  static const steps = [
    ('Home picks', 'Find popular grounds for your next match.'),
    ('Explore map', 'Compare nearby pitches by price.'),
    ('Book a slot', 'Open a ground and pick a free time.'),
    ('Squad & bill split', 'Choose a team and check your share at checkout.'),
    ('Alerts', 'Check the bell for booking updates.'),
    ('GroundBot', 'Ask for help finding a ground.'),
  ];
  static const lime = Color(0xffc6f432);
  int index = 0;
  Rect? spot;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    measure();
  }

  void measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box =
          widget.targets[index].currentContext?.findRenderObject()
              as RenderBox?;
      final parent = context.findRenderObject() as RenderBox?;
      if (box == null || parent == null || !box.hasSize) return;
      final rect =
          parent.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
      if (rect != spot) setState(() => spot = rect);
    });
  }

  void next() {
    HapticFeedback.selectionClick();
    if (index == steps.length - 1) {
      widget.onClose();
      return;
    }
    setState(() => index++);
    measure();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 280);
    final top = (spot?.center.dy ?? 0) > size.height / 2;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onClose();
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (spot == null)
              const ColoredBox(color: Color(0xbb000000))
            else
              TweenAnimationBuilder<Rect?>(
                tween: RectTween(begin: spot, end: spot),
                duration: duration,
                curve: Curves.easeOutCubic,
                builder: (_, rect, child) => CustomPaint(painter: _Spot(rect)),
              ),
            SafeArea(
              child: Align(
                alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: 420,
                    maxHeight: size.height * .67,
                  ),
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xff16203a),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: lime),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '${index + 1} / 6   ${steps[index].$1}',
                            style: const TextStyle(
                              color: lime,
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          steps[index].$2,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < steps.length; i++)
                              AnimatedContainer(
                                duration: duration,
                                width: i == index ? 24 : 8,
                                height: 8,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: i == index ? lime : Colors.white38,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 16,
                          children: [
                            TextButton(
                              onPressed: widget.onClose,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Skip'),
                            ),
                            FilledButton(
                              onPressed: next,
                              style: FilledButton.styleFrom(
                                backgroundColor: lime,
                                foregroundColor: Colors.black,
                              ),
                              child: Text(index == 5 ? 'Done' : 'Next'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Spot extends CustomPainter {
  const _Spot(this.rect);
  final Rect? rect;
  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    final hole = rect == null
        ? null
        : RRect.fromRectAndRadius(rect!.inflate(3), const Radius.circular(16));
    if (hole != null) shade.addRRect(hole);
    canvas.drawPath(shade, Paint()..color = const Color(0xbb000000));
    if (hole != null) {
      canvas.drawRRect(
        hole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = _PlayerTourState.lime,
      );
    }
  }

  @override
  bool shouldRepaint(_Spot old) => old.rect != rect;
}
