import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Uploads KONAR Book PDFs and Creative Media drafts to the company Drive.
///
/// The app never holds a Drive password: it asks the server
/// (functions/drive_uploads.js: driveUploadSession) for a one-file Drive
/// upload - the server checks who is asking and picks the folder - and then
/// sends the file straight to Drive.
class GoogleDriveUploadService {
  /// Drive folder of the KONAR Books (the server uploads into it).
  static const String targetFolderId = '125XQXutoTwVnedJBf03qenUXn88BniCx';

  /// Drive folder of the Creative Media Review Board drafts.
  static const String mediaFolderId = '1zfY6b6xuI8GOT1cfUOw3DpXa2u81-BX2';

  /// Replaced in tests: (purpose, name, mime, bytes) -> the upload's result.
  static Future<Map<String, dynamic>> Function(String purpose, String name, String mime, Uint8List bytes)? debugUpload;

  /// Extracts the Google Drive alphanumeric File ID from any sharing or preview URL
  static String? extractFileId(String url) {
    if (url.trim().isEmpty) return null;
    final regExp = RegExp(r'/d/([a-zA-Z0-9_-]+)|id=([a-zA-Z0-9_-]+)');
    final match = regExp.firstMatch(url);
    return match?.group(1) ?? match?.group(2);
  }

  /// Returns the direct binary download endpoint for a Google Drive URL
  static String getDirectDownloadUrl(String url) {
    final fileId = extractFileId(url);
    if (fileId != null && fileId.isNotEmpty) {
      return 'https://drive.usercontent.google.com/download?id=$fileId&export=download';
    }
    return url;
  }

  /// Returns the clean preview URL for a Google Drive URL
  static String getPreviewUrl(String url) {
    final fileId = extractFileId(url);
    if (fileId != null && fileId.isNotEmpty) {
      return 'https://drive.google.com/file/d/$fileId/preview';
    }
    return url;
  }

  /// Uploads a KONAR Book PDF. Returns {status, fileId, driveUrl,
  /// previewUrl, downloadUrl}; throws with a readable message on failure.
  static Future<Map<String, dynamic>> uploadPdfToDrive({required Uint8List pdfBytes, required String fileName}) =>
      _upload('konar_book', fileName, 'application/pdf', pdfBytes);

  /// Uploads a photo or video draft for the Creative Media Review Board.
  static Future<Map<String, dynamic>> uploadMediaToDrive({
    required Uint8List fileBytes,
    required String fileName,
    String? mimeType,
  }) =>
      _upload('media', fileName, mimeType ?? mimeFor(fileName), fileBytes);

  /// The file type from its name (Drive needs it to open the upload).
  static String mimeFor(String name) {
    final ext = name.toLowerCase().split('.').last;
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'mp4' => 'video/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      'mkv' => 'video/x-matroska',
      'pdf' => 'application/pdf',
      _ => 'application/octet-stream',
    };
  }

  static Future<Map<String, dynamic>> _upload(String purpose, String name, String mime, Uint8List bytes) async {
    if (bytes.isEmpty) throw Exception('The file is empty.');
    if (debugUpload != null) return debugUpload!(purpose, name, mime, bytes);
    final HttpsCallableResult<dynamic> session;
    try {
      session = await FirebaseFunctions.instanceFor(region: 'asia-south1')
          .httpsCallable('driveUploadSession', options: HttpsCallableOptions(timeout: const Duration(seconds: 60)))
          .call<dynamic>({'purpose': purpose, 'name': name, 'mime': mime, 'size': bytes.length});
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? 'Drive upload is not available right now.');
    }
    final data = session.data as Map;
    final url = '${data['uploadUrl']}';
    final r = await http.put(Uri.parse(url), headers: {'Content-Type': mime}, body: bytes);
    if (r.statusCode != 200 && r.statusCode != 201) {
      throw Exception('Drive refused the file (${r.statusCode}). Try again.');
    }
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final id = '${j['id'] ?? ''}';
    if (id.isEmpty) throw Exception('Drive did not return the file.');
    // Anyone with the link can view it, so the app opens it (the folder's
    // own sharing covers it too, if this step is not set up yet).
    try {
      await FirebaseFunctions.instanceFor(region: 'asia-south1')
          .httpsCallable('driveUploadShare', options: HttpsCallableOptions(timeout: const Duration(seconds: 60)))
          .call<dynamic>({'purpose': purpose, 'fileId': id});
    } catch (e) {
      debugPrint('Drive share note: $e');
    }
    return {
      'status': 'success',
      'fileId': id,
      'name': j['name'] ?? data['name'] ?? name,
      'driveUrl': 'https://drive.google.com/file/d/$id/view',
      'previewUrl': 'https://drive.google.com/file/d/$id/preview',
      'downloadUrl': 'https://drive.usercontent.google.com/download?id=$id&export=download',
    };
  }
}
