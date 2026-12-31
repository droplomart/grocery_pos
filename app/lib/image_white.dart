import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Makes the photo background white with an edge flood-fill:
/// pixels reachable from the image border whose colour is close to
/// the average border colour become white. The product itself is
/// kept as-is. Runs in an isolate via compute() from the UI.
///
/// Returns JPEG bytes, or the original bytes if decoding fails.
Uint8List whitenBackground(Uint8List input) {
  final decoded = img.decodeImage(input);
  if (decoded == null) return input;
  var image = img.bakeOrientation(decoded);
  if (image.width > 1000) {
    image = img.copyResize(image, width: 1000);
  }
  final w = image.width;
  final h = image.height;
  if (w < 4 || h < 4) return Uint8List.fromList(img.encodeJpg(image));

  // Average border colour = background reference.
  var rSum = 0, gSum = 0, bSum = 0, count = 0;
  void sample(int x, int y) {
    final p = image.getPixel(x, y);
    rSum += p.r.toInt();
    gSum += p.g.toInt();
    bSum += p.b.toInt();
    count++;
  }

  for (var x = 0; x < w; x += 4) {
    sample(x, 0);
    sample(x, h - 1);
  }
  for (var y = 0; y < h; y += 4) {
    sample(0, y);
    sample(w - 1, y);
  }
  final refR = rSum ~/ count;
  final refG = gSum ~/ count;
  final refB = bSum ~/ count;

  bool isBackground(int x, int y) {
    final p = image.getPixel(x, y);
    final dr = p.r.toInt() - refR;
    final dg = p.g.toInt() - refG;
    final db = p.b.toInt() - refB;
    // Squared distance; ~48 per-channel tolerance.
    return dr * dr + dg * dg + db * db < 48 * 48 * 3;
  }

  final visited = Uint8List(w * h);
  final stack = <int>[];
  void push(int x, int y) {
    if (x < 0 || y < 0 || x >= w || y >= h) return;
    final i = y * w + x;
    if (visited[i] != 0) return;
    if (!isBackground(x, y)) return;
    visited[i] = 1;
    stack.add(i);
  }

  for (var x = 0; x < w; x++) {
    push(x, 0);
    push(x, h - 1);
  }
  for (var y = 0; y < h; y++) {
    push(0, y);
    push(w - 1, y);
  }
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final x = i % w;
    final y = i ~/ w;
    image.setPixelRgb(x, y, 255, 255, 255);
    push(x + 1, y);
    push(x - 1, y);
    push(x, y + 1);
    push(x, y - 1);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 88));
}
