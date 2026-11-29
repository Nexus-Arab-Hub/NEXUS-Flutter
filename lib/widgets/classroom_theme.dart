import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/workspace_model.dart';
import 'detailed_workspace_card.dart';
import 'nexus_ui/nexus_ui.dart';
import '../core/theme/app_typography.dart';

/// A classroom's own look: a colour gradient and a playful doodle pattern,
/// picked stably from the workspace id. The same theme is used everywhere
/// the workspace appears (overview banner, workspace list, Home strip), so
/// each classroom keeps "its" colour across the app.
class ClassroomTheme {
  const ClassroomTheme({
    required this.colors,
    required this.pattern,
    required this.icon,
  });

  /// Gradient, light → deep.
  final List<Color> colors;

  /// 0..9 — which doodle set is painted on the banner.
  final int pattern;

  /// Subject icon (AI, code, music…) from the existing subject matcher.
  final IconData icon;

  Color get main => colors[colors.length ~/ 2];
  Color get deep => colors.last;
}

const List<List<Color>> _classroomGradients = [
  [Color(0xFFFF7EA0), Color(0xFFE0466A), Color(0xFF8A1E3A)], // berry
  [Color(0xFF8FB4FF), Color(0xFF5B8DEF), Color(0xFF2B4C9B)], // ocean
  [Color(0xFFFFB36B), Color(0xFFFF7A59), Color(0xFFC2410C)], // sunset
  [Color(0xFF6FD3A4), Color(0xFF2F9E6B), Color(0xFF1B5E40)], // mint
  [Color(0xFFB79BFF), Color(0xFF8E5BEF), Color(0xFF4A2A8F)], // grape
  [Color(0xFF6FE0DA), Color(0xFF1FB5B0), Color(0xFF0E6764)], // lagoon
  [Color(0xFFFFC56B), Color(0xFFF2A93B), Color(0xFFB45309)], // honey
  [Color(0xFF8AA4C2), Color(0xFF4F6D8F), Color(0xFF233547)], // slate
  [Color(0xFFD05A74), Color(0xFF9B2340), Color(0xFF5C0F1D)], // maroon
  [Color(0xFF8C9BFF), Color(0xFF4F5BD5), Color(0xFF232A7A)], // indigo
  [Color(0xFF7DD3FC), Color(0xFF0EA5E9), Color(0xFF075985)], // sky
  [Color(0xFFF0ABFC), Color(0xFFC026D3), Color(0xFF701A75)], // magenta
  [Color(0xFFBEF264), Color(0xFF65A30D), Color(0xFF365314)], // lime
  [Color(0xFFE2B48C), Color(0xFFA0522D), Color(0xFF5D2E12)], // cocoa
  [Color(0xFFFF8A80), Color(0xFFE53935), Color(0xFF8E1B16)], // cherry
];

/// Gives every classroom of the user its OWN colour: ids are assigned the
/// least-used colour in the order the classrooms are listed, and the choice
/// is remembered on the device so a classroom never changes colour.
class ClassroomColors {
  ClassroomColors._();

  static const String _prefsKey = 'nexus_classroom_colors';
  static final Map<String, int> _assigned = {};
  static bool _loaded = false;
  static Future<void>? _loading;

  /// Bumps when assignments change, so visible tiles can repaint.
  static final ValueNotifier<int> version = ValueNotifier(0);

  static Future<void> _ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getStringList(_prefsKey) ?? const [];
        for (final entry in raw) {
          final i = entry.lastIndexOf('=');
          if (i <= 0) continue;
          final idx = int.tryParse(entry.substring(i + 1));
          if (idx == null) continue;
          _assigned.putIfAbsent(
            entry.substring(0, i),
            () => idx % _classroomGradients.length,
          );
        }
      } catch (_) {
        // Preferences unavailable (tests): colours still differ in memory.
      }
      _loaded = true;
    }();
  }

  static Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _prefsKey,
        [for (final e in _assigned.entries) '${e.key}=${e.value}'],
      );
    } catch (_) {}
  }

  static String _keyOf(WorkspaceModel w) => w.id.isNotEmpty ? w.id : w.title;

  /// Call with the user's classrooms (in list order) once they are loaded.
  static Future<void> prepare(Iterable<WorkspaceModel> workspaces) async {
    final wasLoaded = _loaded;
    await _ensureLoaded();
    var changed = !wasLoaded;
    for (final w in workspaces) {
      final key = _keyOf(w);
      if (key.isEmpty || _assigned.containsKey(key)) continue;
      _assigned[key] = _leastUsedColour();
      changed = true;
    }
    if (changed) {
      version.value++;
      await _save();
    }
  }

  static int _leastUsedColour() {
    final counts = List<int>.filled(_classroomGradients.length, 0);
    for (final v in _assigned.values) {
      counts[v % counts.length]++;
    }
    var best = 0;
    for (var i = 1; i < counts.length; i++) {
      if (counts[i] < counts[best]) best = i;
    }
    return best;
  }

  static int indexFor(WorkspaceModel w) {
    final key = _keyOf(w);
    final known = _assigned[key];
    if (known != null) return known;
    // Saved choices not read yet: show a temporary colour, don't store it.
    if (!_loaded) {
      unawaited(prepare([w]));
      return _hash(key) % _classroomGradients.length;
    }
    // Not prepared yet (e.g. opened from a deep link): assign now.
    final idx = _leastUsedColour();
    if (key.isNotEmpty) {
      _assigned[key] = idx;
      unawaited(_save());
    }
    return idx;
  }
}

int _hash(String key) {
  var h = 7;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

ClassroomTheme classroomThemeFor(WorkspaceModel workspace) {
  final idx = ClassroomColors.indexFor(workspace);
  return ClassroomTheme(
    colors: _classroomGradients[idx % _classroomGradients.length],
    // 10 doodle sets: the first ten classrooms all look different.
    pattern: idx % 10,
    icon: workspaceAccentFor(workspace).icon,
  );
}

/// Gradient + animated doodles + the glass shine. Fills its parent; put
/// content on top with a Stack.
class ClassroomArt extends StatelessWidget {
  const ClassroomArt({
    super.key,
    required this.theme,
    this.showIcon = true,
    this.iconSize = 120,
    this.dense = false,
    this.shine = true,
    this.shineDelay = Duration.zero,
  });

  final ClassroomTheme theme;
  final bool showIcon;
  final double iconSize;

  /// Fewer, smaller doodles (small tiles / circles).
  final bool dense;
  final bool shine;
  final Duration shineDelay;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: theme.colors,
            ),
          ),
        ),
        // soft light blob in the corner
        Positioned(
          right: -40,
          top: -50,
          child: Container(
            width: 180,
            height: 180,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  Colors.white.withValues(alpha: .28),
                  Colors.white.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
        // Drawn once. It used to drift on a 16 s loop, which kept every
        // screen showing a workspace (Home, Workspaces) redrawing 60 times a
        // second with the GPU ~94% busy while the user did nothing.
        RepaintBoundary(
          child: CustomPaint(
            painter: _DoodlePainter(
              pattern: theme.pattern,
              t: 0,
              dense: dense,
            ),
          ),
        ),
        if (showIcon)
          Positioned(
            right: dense ? -6 : 12,
            bottom: dense ? -8 : -14,
            child: Transform.rotate(
              angle: -.18,
              child: Icon(
                theme.icon,
                size: iconSize,
                color: Colors.white.withValues(alpha: .16),
              ),
            ),
          ),
        if (shine)
          SheenSweep(
            force: true,
            opacity: .28,
            duration: const Duration(milliseconds: 9000),
            delay: shineDelay,
          ),
      ],
    );
  }
}

/// Playful doodles in white: confetti, waves, stars, orbits, blobs.
class _DoodlePainter extends CustomPainter {
  _DoodlePainter({required this.pattern, required this.t, required this.dense});

  final int pattern;
  final double t;
  final bool dense;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final drift = math.sin(t * 2 * math.pi);
    final drift2 = math.cos(t * 2 * math.pi);
    final scale = dense ? .45 : 1.0;

    final stroke = Paint()
      ..color = Colors.white.withValues(alpha: .32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (dense ? 1.6 : 2.4)
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = Colors.white.withValues(alpha: .22);
    final faint = Paint()..color = Colors.white.withValues(alpha: .12);

    void squiggle(Offset start, double len, double amp) {
      final path = Path()..moveTo(start.dx, start.dy);
      for (var x = 0.0; x <= len; x += 4) {
        path.lineTo(
          start.dx + x,
          start.dy + math.sin(x / (len / 3) * math.pi) * amp,
        );
      }
      canvas.drawPath(path, stroke);
    }

    void star(Offset c, double r, Paint paint) {
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final rr = i.isEven ? r : r * .45;
        final a = -math.pi / 2 + i * math.pi / 5;
        final p = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, paint);
    }

    void plus(Offset c, double r) {
      canvas.drawLine(c - Offset(r, 0), c + Offset(r, 0), stroke);
      canvas.drawLine(c - Offset(0, r), c + Offset(0, r), stroke);
    }

    void triangle(Offset c, double r, double rot) {
      final path = Path();
      for (var i = 0; i < 3; i++) {
        final a = rot + i * 2 * math.pi / 3;
        final p = c + Offset(math.cos(a) * r, math.sin(a) * r);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, stroke);
    }

    void glyph(Canvas c, String text, Offset at, double fontSize) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: AppTypography.sansFamily,
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            color: Colors.white.withValues(alpha: .3),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, at - Offset(tp.width / 2, 0));
    }

    switch (pattern) {
      case 0: // confetti
        canvas.drawCircle(
            Offset(w * .62 + 6 * drift, h * .22), 14 * scale, stroke);
        canvas.drawCircle(Offset(w * .82, h * .58 + 5 * drift2), 6 * scale, fill);
        triangle(Offset(w * .48, h * .7 + 4 * drift), 12 * scale, t * math.pi);
        squiggle(Offset(w * .7, h * .38), 60 * scale, 6 * scale);
        plus(Offset(w * .9 + 3 * drift2, h * .18), 7 * scale);
        canvas.drawCircle(Offset(w * .38, h * .16), 4 * scale, fill);
        canvas.drawCircle(Offset(w * .56, h * .46), 3 * scale, fill);
        break;
      case 1: // waves
        for (var i = 0; i < 4; i++) {
          final path = Path();
          final y0 = h * (.55 + i * .11);
          path.moveTo(0, y0);
          for (var x = 0.0; x <= w; x += 6) {
            path.lineTo(
              x,
              y0 +
                  math.sin((x / w) * 4 * math.pi + t * 2 * math.pi + i) *
                      7 *
                      scale,
            );
          }
          canvas.drawPath(
            path,
            Paint()
              ..color = Colors.white.withValues(alpha: .16 + i * .05)
              ..style = PaintingStyle.stroke
              ..strokeWidth = dense ? 1.4 : 2.2,
          );
        }
        canvas.drawCircle(Offset(w * .78, h * .22 + 4 * drift), 16 * scale, faint);
        canvas.drawCircle(Offset(w * .78, h * .22 + 4 * drift), 16 * scale, stroke);
        break;
      case 2: // dot grid + stars
        final gap = dense ? 10.0 : 16.0;
        for (var x = w * .45; x < w; x += gap) {
          for (var y = 8.0; y < h * .55; y += gap) {
            canvas.drawCircle(Offset(x, y), dense ? 1 : 1.6, faint);
          }
        }
        star(Offset(w * .7 + 4 * drift, h * .3), 12 * scale, fill);
        star(Offset(w * .88, h * .62 + 4 * drift2), 7 * scale, fill);
        star(Offset(w * .52, h * .78), 5 * scale, fill);
        squiggle(Offset(w * .55, h * .5), 50 * scale, 5 * scale);
        break;
      case 3: // orbits
        final c = Offset(w * .78, h * .3);
        for (var i = 1; i <= 3; i++) {
          canvas.drawCircle(
            c,
            i * 22 * scale,
            Paint()
              ..color = Colors.white.withValues(alpha: .14 + .06 * (3 - i))
              ..style = PaintingStyle.stroke
              ..strokeWidth = dense ? 1.2 : 1.8,
          );
          final a = t * 2 * math.pi * (i.isEven ? -1 : 1) + i;
          canvas.drawCircle(
            c + Offset(math.cos(a), math.sin(a)) * (i * 22 * scale),
            (dense ? 2.5 : 4.5),
            fill,
          );
        }
        canvas.drawCircle(c, 8 * scale, fill);
        plus(Offset(w * .48, h * .2), 6 * scale);
        canvas.drawCircle(Offset(w * .55, h * .75), 3 * scale, fill);
        break;
      case 5: // maths: symbols + a little graph
        glyph(canvas, '∑', Offset(w * .6, h * .12 + 3 * drift), 30 * scale);
        glyph(canvas, 'π', Offset(w * .84, h * .42), 24 * scale);
        glyph(canvas, 'x²', Offset(w * .5, h * .62 + 3 * drift2), 18 * scale);
        final graph = Path()..moveTo(w * .62, h * .9);
        for (var i = 0; i <= 20; i++) {
          final x = w * .62 + i * (w * .34 / 20);
          final y = h * .9 - (i / 20) * (i / 20) * h * .32 -
              math.sin(i / 3 + t * 2 * math.pi) * 3;
          graph.lineTo(x, y);
        }
        canvas.drawPath(graph, stroke);
        canvas.drawLine(Offset(w * .6, h * .92), Offset(w * .98, h * .92),
            Paint()..color = Colors.white.withValues(alpha: .22)..strokeWidth = 1.5);
        break;
      case 6: // circuit board
        final node = Paint()..color = Colors.white.withValues(alpha: .35);
        final lines = <List<Offset>>[
          [Offset(w * .45, h * .2), Offset(w * .62, h * .2), Offset(w * .7, h * .32), Offset(w * .95, h * .32)],
          [Offset(w * .55, h * .55), Offset(w * .72, h * .55), Offset(w * .8, h * .7), Offset(w * .98, h * .7)],
          [Offset(w * .78, h * .05), Offset(w * .78, h * .2), Offset(w * .9, h * .2)],
        ];
        for (final l in lines) {
          final path = Path()..moveTo(l.first.dx, l.first.dy);
          for (final pt in l.skip(1)) {
            path.lineTo(pt.dx, pt.dy);
          }
          canvas.drawPath(path, stroke);
          canvas.drawCircle(l.first, 4 * scale + 1, node);
          canvas.drawCircle(l.last, 4 * scale + 1, node);
        }
        // a pulse travelling along the first trace
        final pulse = lines[0];
        final seg = (t * 3).floor() % 3;
        final f = (t * 3) % 1;
        canvas.drawCircle(
          Offset.lerp(pulse[seg], pulse[seg + 1], f)!,
          3.5 * scale + 1,
          Paint()..color = Colors.white.withValues(alpha: .7),
        );
        break;
      case 7: // music notes
        glyph(canvas, '♪', Offset(w * .58, h * .16 + 5 * drift), 30 * scale);
        glyph(canvas, '♫', Offset(w * .8, h * .38 + 5 * drift2), 34 * scale);
        glyph(canvas, '♩', Offset(w * .5, h * .62), 22 * scale);
        for (var i = 0; i < 5; i++) {
          final y = h * (.78 + i * .04);
          canvas.drawLine(
            Offset(w * .45, y),
            Offset(w, y),
            Paint()
              ..color = Colors.white.withValues(alpha: .16)
              ..strokeWidth = 1.2,
          );
        }
        break;
      case 8: // code
        glyph(canvas, '</>', Offset(w * .56, h * .14 + 3 * drift), 26 * scale);
        glyph(canvas, '{ }', Offset(w * .8, h * .44 + 3 * drift2), 24 * scale);
        glyph(canvas, '01', Offset(w * .5, h * .66), 16 * scale);
        glyph(canvas, '10', Offset(w * .66, h * .78), 13 * scale);
        // blinking cursor
        if ((t * 8).floor().isEven) {
          canvas.drawRect(
            Rect.fromLTWH(w * .9, h * .14, 3 * scale + 1, 20 * scale),
            Paint()..color = Colors.white.withValues(alpha: .45),
          );
        }
        break;
      case 9: // chemistry: hexagon molecule + bubbles
        void hexagon(Offset c, double r) {
          final path = Path();
          for (var i = 0; i < 6; i++) {
            final a = math.pi / 6 + i * math.pi / 3;
            final pt = c + Offset(math.cos(a), math.sin(a)) * r;
            if (i == 0) {
              path.moveTo(pt.dx, pt.dy);
            } else {
              path.lineTo(pt.dx, pt.dy);
            }
          }
          path.close();
          canvas.drawPath(path, stroke);
        }
        final r = 16 * scale;
        final c1 = Offset(w * .66, h * .3);
        hexagon(c1, r);
        final c2 = c1 + Offset(r * math.sqrt(3), 0);
        hexagon(c2, r);
        canvas.drawLine(c2 + Offset(r * .87, -r * .5),
            c2 + Offset(r * 1.8, -r * 1.1), stroke);
        canvas.drawCircle(c2 + Offset(r * 1.9, -r * 1.2), 4 * scale, fill);
        for (var i = 0; i < 4; i++) {
          final rise = ((t + i * .25) % 1);
          canvas.drawCircle(
            Offset(w * (.52 + i * .1), h * (.95 - rise * .45)),
            (2 + i) * scale + 1,
            Paint()
              ..color = Colors.white.withValues(alpha: .3 * (1 - rise))
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4,
          );
        }
        break;
      default: // blobs + plus signs
        final blob = Path()
          ..addOval(Rect.fromCircle(
            center: Offset(w * .74 + 6 * drift, h * .34),
            radius: 30 * scale,
          ));
        canvas.drawPath(blob, faint);
        canvas.drawCircle(
          Offset(w * .9, h * .7 + 5 * drift2),
          18 * scale,
          faint,
        );
        plus(Offset(w * .55, h * .24), 8 * scale);
        plus(Offset(w * .86, h * .2), 5 * scale);
        plus(Offset(w * .6, h * .72 + 3 * drift), 6 * scale);
        squiggle(Offset(w * .45, h * .5), 46 * scale, 5 * scale);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _DoodlePainter old) =>
      old.t != t || old.pattern != pattern || old.dense != dense;
}

/// Rounded square tile with the classroom art (workspace list).
class ClassroomTile extends StatelessWidget {
  const ClassroomTile({
    super.key,
    required this.workspace,
    this.size = 60,
    this.radius = 20,
    this.circle = false,
    this.shineDelay = Duration.zero,
  });

  final WorkspaceModel workspace;
  final double size;
  final double radius;
  final bool circle;
  final Duration shineDelay;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: ClassroomColors.version,
      builder: (context, _, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final theme = classroomThemeFor(workspace);
    final content = SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClassroomArt(
            theme: theme,
            dense: true,
            showIcon: false,
            shineDelay: shineDelay,
          ),
          Center(
            child: Text(
              nexusInitials(workspace.title),
              style: TextStyle(
                fontSize: size * .28,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                shadows: const [
                  Shadow(color: Color(0x33000000), blurRadius: 6),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: theme.main.withValues(alpha: .32),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: circle
          ? ClipOval(child: content)
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: content,
            ),
    );
  }
}
