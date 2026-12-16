import 'package:material_ui/material_ui.dart';

import 'theme.dart';

// The GitHub mark, drawn from its SVG path so it stays crisp and takes the
// palette's colours. The path parser handles only the commands this mark uses.

const _githubPath =
    'M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12';

/// Minimal SVG path parser for drawing paths like the GitHub brand mark.
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = RegExp(
    r'[MmLlHhVvCcSsQqTtZz]|-?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?',
  ).allMatches(d).map((m) => m.group(0)!).toList();
  var i = 0;
  var cmd = '';
  double x = 0, y = 0, sx = 0, sy = 0, cx = 0, cy = 0;
  var lastCmd = '';
  double next() => double.parse(tokens[i++]);
  bool isNum() =>
      i < tokens.length && !RegExp(r'^[A-Za-z]$').hasMatch(tokens[i]);
  while (i < tokens.length) {
    if (!isNum()) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'Z':
        path.close();
        x = sx;
        y = sy;
        break;
      case 'M':
        var nx = next(), ny = next();
        if (rel) {
          nx += x;
          ny += y;
        }
        path.moveTo(nx, ny);
        x = nx;
        y = ny;
        sx = nx;
        sy = ny;
        cmd = rel ? 'l' : 'L';
        break;
      case 'L':
        var nx = next(), ny = next();
        if (rel) {
          nx += x;
          ny += y;
        }
        path.lineTo(nx, ny);
        x = nx;
        y = ny;
        break;
      case 'H':
        var nx = next();
        if (rel) nx += x;
        path.lineTo(nx, y);
        x = nx;
        break;
      case 'V':
        var ny = next();
        if (rel) ny += y;
        path.lineTo(x, ny);
        y = ny;
        break;
      case 'C':
        var x1 = next(),
            y1 = next(),
            x2 = next(),
            y2 = next(),
            nx = next(),
            ny = next();
        if (rel) {
          x1 += x;
          y1 += y;
          x2 += x;
          y2 += y;
          nx += x;
          ny += y;
        }
        path.cubicTo(x1, y1, x2, y2, nx, ny);
        cx = x2;
        cy = y2;
        x = nx;
        y = ny;
        break;
      case 'S':
        var x2 = next(), y2 = next(), nx = next(), ny = next();
        if (rel) {
          x2 += x;
          y2 += y;
          nx += x;
          ny += y;
        }
        final c = lastCmd == 'C' || lastCmd == 'S';
        final x1 = c ? 2 * x - cx : x, y1 = c ? 2 * y - cy : y;
        path.cubicTo(x1, y1, x2, y2, nx, ny);
        cx = x2;
        cy = y2;
        x = nx;
        y = ny;
        break;
      case 'Q':
        var x1 = next(), y1 = next(), nx = next(), ny = next();
        if (rel) {
          x1 += x;
          y1 += y;
          nx += x;
          ny += y;
        }
        path.quadraticBezierTo(x1, y1, nx, ny);
        cx = x1;
        cy = y1;
        x = nx;
        y = ny;
        break;
      case 'T':
        var nx = next(), ny = next();
        if (rel) {
          nx += x;
          ny += y;
        }
        final c = lastCmd == 'Q' || lastCmd == 'T';
        final x1 = c ? 2 * x - cx : x, y1 = c ? 2 * y - cy : y;
        path.quadraticBezierTo(x1, y1, nx, ny);
        cx = x1;
        cy = y1;
        x = nx;
        y = ny;
        break;
    }
    lastCmd = cmd.toUpperCase();
  }
  return path;
}

class _PathPainter extends CustomPainter {
  _PathPainter(this.path, this.color, this.vb);
  final Path path;
  final Color color;
  final double vb;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / vb, size.height / vb);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_PathPainter old) => old.color != color;
}

final Path _githubParsed = parseSvgPath(_githubPath);

/// Crisp, anti-aliased GitHub vector mark.
class GitHubIcon extends StatelessWidget {
  const GitHubIcon({super.key, this.size = 16, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.pal.muted;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _PathPainter(_githubParsed, c, 24)),
    );
  }
}
