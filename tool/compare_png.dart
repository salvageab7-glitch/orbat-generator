import 'dart:io';

import 'package:image/image.dart' as img;

void main(List<String> args) {
  final img.Image a = img.decodePng(File(args[0]).readAsBytesSync())!;
  final img.Image b = img.decodePng(File(args[1]).readAsBytesSync())!;
  print('A ${a.width}x${a.height}  B ${b.width}x${b.height}');
  if (a.width != b.width || a.height != b.height) return;
  var diff = 0;
  var maxDelta = 0;
  var sum = 0;
  for (final p in a) {
    final q = b.getPixel(p.x, p.y);
    final int d = (p.r.toInt() - q.r.toInt()).abs() +
        (p.g.toInt() - q.g.toInt()).abs() +
        (p.b.toInt() - q.b.toInt()).abs() +
        (p.a.toInt() - q.a.toInt()).abs();
    if (d > 0) {
      diff++;
      sum += d;
      if (d > maxDelta) maxDelta = d;
    }
  }
  final total = a.width * a.height;
  print('diffPixels=$diff / $total (${(diff * 100 / total).toStringAsFixed(4)}%) '
      'maxChannelSumDelta=$maxDelta avgDelta=${diff == 0 ? 0 : (sum / diff / 4).toStringAsFixed(3)}');
}
