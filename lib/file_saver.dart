import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_file/connect_screen.dart';

Future<File> saveReceivedFile(Uint8List bytes, String fileName) async {
  Directory dir;

  if (Platform.isAndroid) {
    dir = Directory('/storage/emulated/0/Download');
  } else {
    dir = await getApplicationDocumentsDirectory();
  }

  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }

  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);

  return file;
}

Future<void> deleteTempFile(File? file) async {
  if (file == null) return;
  try {
    if (await file.exists()) {
      await file.delete();
      debugPrint('🗑️ Temp file deleted: ${file.path}');
    }
  } catch (e) {
    debugPrint('⚠️ Failed to delete temp file: $e');
  }
}

Future<void> deleteTempFiles(List<ReceivedFile> files) async {
  for (var file in files) {
    await deleteTempFile(file.file);
  }
}
