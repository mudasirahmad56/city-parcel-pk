import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'config.dart';
import 'data/store.dart' show Problem;

/// Downloads a picture from a web address, for a Facebook or Google photo.
Future<Uint8List> downloadPicture(String url) async {
  final data = await NetworkAssetBundle(Uri()).load(url);
  return data.buffer.asUint8List();
}

/// Makes a picture small: 240 pixels wide at most, as PNG, in base64 text.
/// If it is still too big, smaller sizes are tried. Gives a Problem if nothing fits.
Future<String> smallPicture(Uint8List bytes) async {
  for (final width in [240, 160, 120]) {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (data != null && data.lengthInBytes <= profilePhotoBytes) {
      return base64Encode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    }
  }
  throw Problem('This picture is too big. Try another one.');
}
