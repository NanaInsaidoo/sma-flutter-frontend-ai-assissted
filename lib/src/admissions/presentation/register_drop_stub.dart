import 'dart:typed_data';

import 'package:flutter/widgets.dart';

bool get supportsDrop => false;

VoidCallback listenForDrop(
  GlobalKey target,
  void Function(String, Uint8List) onFile,
) => () {};
