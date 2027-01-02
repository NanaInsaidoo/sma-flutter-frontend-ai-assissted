// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:html' as html;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

bool get supportsDrop => true;

VoidCallback listenForDrop(
  GlobalKey target,
  void Function(String, Uint8List) onFile,
) {
  bool overTarget(html.MouseEvent event) {
    final box = target.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return false;
    final point = Offset(event.client.x.toDouble(), event.client.y.toDouble());
    return (Offset.zero & box.size).contains(box.globalToLocal(point));
  }

  final drag = html.document.onDragOver.listen((event) {
    if (overTarget(event)) event.preventDefault();
  });
  final drop = html.document.onDrop.listen((event) async {
    if (!overTarget(event)) return;
    event.preventDefault();
    final files = event.dataTransfer.files;
    if (files == null || files.length != 1) {
      onFile('', Uint8List(0));
      return;
    }
    final file = files.single;
    if (file.size > 2 * 1024 * 1024) {
      onFile(file.name, Uint8List(0));
      return;
    }
    final reader = html.FileReader();
    final loaded = reader.onLoadEnd.first;
    reader.readAsArrayBuffer(file);
    await loaded;
    final bytes = reader.result;
    onFile(file.name, bytes is Uint8List ? bytes : Uint8List(0));
  });
  return () {
    drag.cancel();
    drop.cancel();
  };
}
