import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

ImageProvider<Object>? adaptiveImageProvider(String? source) {
  final value = source?.trim();
  if (value == null || value.isEmpty) return null;

  if (value.startsWith('data:image/')) {
    final comma = value.indexOf(',');
    if (comma != -1) {
      return MemoryImage(base64Decode(value.substring(comma + 1)));
    }
  }

  if (value.startsWith('http://') ||
      value.startsWith('https://') ||
      value.startsWith('blob:')) {
    return NetworkImage(value);
  }

  if (kIsWeb) {
    return NetworkImage(value);
  }

  return FileImage(File(value));
}

Widget adaptiveImage(
  String source, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
  Widget? errorBuilder,
}) {
  final provider = adaptiveImageProvider(source);
  if (provider == null) {
    return errorBuilder ?? const SizedBox.shrink();
  }
  return Image(
    image: provider,
    width: width,
    height: height,
    fit: fit,
    errorBuilder: (context, error, stackTrace) {
      return errorBuilder ?? const SizedBox.shrink();
    },
  );
}
