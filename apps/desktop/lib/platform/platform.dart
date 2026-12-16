import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a web link in the default browser. Only http(s) links are opened.
typedef UrlOpener = Future<bool> Function(String url);

Future<bool> openExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return false;
  }
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on PlatformException {
    // The native side is missing (a stale build) or the OS refused to open it.
    return false;
  }
}

/// Shows a folder in the file manager. For a file, shows its folder.
Future<bool> revealPath(String path) async {
  try {
    final type = FileSystemEntity.typeSync(path);
    final folder = type == FileSystemEntityType.directory
        ? path
        : File(path).parent.path;
    return await launchUrl(Uri.directory(folder));
  } on PlatformException {
    return false;
  }
}

Future<void> copyToClipboard(String text) =>
    Clipboard.setData(ClipboardData(text: text));
