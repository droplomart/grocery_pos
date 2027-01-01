import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Conservative white-background cleanup.
///
/// Only a background that is already near-white and low-saturation
/// is touched: flood-fill from the border through pixels that are
/// bright (>= 205 on every channel) and nearly grey/white
/// (channel spread <= 28). Coloured, dark or shiny backgrounds —
/// and any edge with colour or shadow — stop the fill, so a white
/// product box is not eaten away. When in doubt the original photo
/// is returned unchanged: a real background is better than a
/// damaged product.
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
  Uint8List original() => Uint8List.fromList(img.encodeJpg(image, quality: 88));
  if (w < 4 || h < 4) return original();

  bool isNearWhite(int x, int y) {
    final p = image.getPixel(x, y);
    final r = p.r.toInt();
    final g = p.g.toInt();
    final b = p.b.toInt();
    final lo = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final hi = r > g ? (r > b ? r : b) : (g > b ? g : b);
    // Bright and low saturation only. Anything coloured, dark or
    // gradient/shiny is treated as product or real background and
    // is left alone.
    return lo >= 205 && hi - lo <= 28;
  }

  // The border must mostly be near-white, otherwise this photo has
  // a real (dark/coloured/shiny) background — keep it as-is.
  var borderTotal = 0;
  var borderWhite = 0;
  void sampleBorder(int x, int y) {
    borderTotal++;
    if (isNearWhite(x, y)) borderWhite++;
  }

  for (var x = 0; x < w; x += 3) {
    sampleBorder(x, 0);
    sampleBorder(x, h - 1);
  }
  for (var y = 0; y < h; y += 3) {
    sampleBorder(0, y);
    sampleBorder(w - 1, y);
  }
  if (borderTotal == 0 || borderWhite / borderTotal < 0.6) {
    return original();
  }

  final visited = Uint8List(w * h);
  final stack = <int>[];
  void push(int x, int y) {
    if (x < 0 || y < 0 || x >= w || y >= h) return;
    final i = y * w + x;
    if (visited[i] != 0) return;
    if (!isNearWhite(x, y)) return;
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
  var whitened = 0;
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final x = i % w;
    final y = i ~/ w;
    whitened++;
    push(x + 1, y);
    push(x - 1, y);
    push(x, y + 1);
    push(x, y - 1);
  }

  // Safety: if the fill would whiten most of the photo it has
  // leaked into the product — keep the original instead.
  if (whitened > w * h * 0.85) return original();

  for (var i = 0; i < w * h; i++) {
    if (visited[i] != 0) {
      image.setPixelRgb(i % w, i ~/ w, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 88));
}
