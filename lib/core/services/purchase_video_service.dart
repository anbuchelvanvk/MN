import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// A video saved in the purchase Drive folder.
class DriveVideo {
  final String fileId;
  final String url;
  final String name;
  const DriveVideo(this.fileId, this.url, this.name);
}

/// The unboxing video: recorded (or picked) on the phone and sent straight
/// to the Purchase Department's Drive folder as "<parcel ID>_Unboxing.mp4".
///
/// The server (purchaseVideoSession) checks the person is in the Purchase
/// Department and opens a Drive upload for that one file; the phone then
/// sends the video in 8 MB pieces, picking up where it stopped if the
/// network drops.
class PurchaseVideoService {
  PurchaseVideoService._();

  /// Tests: used instead of the camera / gallery.
  @visibleForTesting
  static Future<XFile?> Function(bool camera)? debugPick;

  /// Tests: used instead of the upload.
  @visibleForTesting
  static Future<DriveVideo> Function(String parcelId, XFile file, void Function(double) onProgress)? debugUpload;

  static Future<XFile?> pick({required bool camera}) {
    if (debugPick != null) return debugPick!(camera);
    final picker = ImagePicker();
    return camera
        ? picker.pickVideo(source: ImageSource.camera, maxDuration: const Duration(minutes: 30))
        : picker.pickVideo(source: ImageSource.gallery);
  }

  static const _piece = 8 * 1024 * 1024; // a multiple of 256 KB, as Drive asks

  static String _ext(XFile f) {
    final n = f.name.toLowerCase();
    final dot = n.lastIndexOf('.');
    final e = dot == -1 ? '' : n.substring(dot + 1);
    return const {'mp4', 'mov', '3gp', 'webm', 'mkv', 'm4v'}.contains(e) ? e : 'mp4';
  }

  static String _mime(String ext) => switch (ext) {
        'mov' => 'video/quicktime',
        '3gp' => 'video/3gpp',
        'webm' => 'video/webm',
        'mkv' => 'video/x-matroska',
        _ => 'video/mp4',
      };

  static Future<Uint8List> _read(XFile f, int start, int end) async {
    final b = BytesBuilder(copy: false);
    await for (final c in f.openRead(start, end)) {
      b.add(c);
    }
    return b.takeBytes();
  }

  static DriveVideo _done(http.Response r, String name) {
    final j = jsonDecode(r.body) as Map;
    final id = '${j['id'] ?? ''}';
    if (id.isEmpty) throw Exception('Drive did not give the file back.');
    return DriveVideo(id, 'https://drive.google.com/file/d/$id/view', '${j['name'] ?? name}');
  }

  /// Where Drive has the upload up to (the next byte to send), or the
  /// finished file.
  static Future<(int, DriveVideo?)> _status(String url, int size, String name) async {
    final r = await http.put(Uri.parse(url), headers: {'Content-Range': 'bytes */$size'});
    if (r.statusCode == 200 || r.statusCode == 201) return (size, _done(r, name));
    if (r.statusCode == 308) {
      final range = r.headers['range'];
      return (range == null ? 0 : int.parse(range.split('-').last) + 1, null);
    }
    throw Exception('The upload stopped (${r.statusCode}). Try again.');
  }

  static Future<DriveVideo> upload(String parcelId, XFile file, {void Function(double)? onProgress}) async {
    final progress = onProgress ?? (_) {};
    if (debugUpload != null) return debugUpload!(parcelId, file, progress);
    final size = await file.length();
    if (size <= 0) throw Exception('The video is empty.');
    final ext = _ext(file);
    final res = await FirebaseFunctions.instanceFor(region: 'asia-south1')
        .httpsCallable('purchaseVideoSession', options: HttpsCallableOptions(timeout: const Duration(seconds: 60)))
        .call<dynamic>({'parcelId': parcelId, 'size': size, 'mime': _mime(ext), 'ext': ext});
    final data = res.data as Map;
    final url = '${data['uploadUrl']}';
    final name = '${data['name']}';
    var start = 0;
    var fails = 0;
    while (true) {
      if (start >= size) {
        final (_, v) = await _status(url, size, name);
        if (v != null) return v;
        throw Exception('Drive did not finish the video. Try again.');
      }
      final end = min(start + _piece, size);
      try {
        final bytes = await _read(file, start, end);
        final r = await http.put(Uri.parse(url),
            headers: {'Content-Range': 'bytes $start-${end - 1}/$size'}, body: bytes);
        if (r.statusCode == 200 || r.statusCode == 201) {
          progress(1);
          return _done(r, name);
        }
        if (r.statusCode == 308) {
          final range = r.headers['range'];
          start = range == null ? 0 : int.parse(range.split('-').last) + 1;
          fails = 0;
          progress(start / size);
          continue;
        }
        if (r.statusCode < 500) throw Exception('Drive refused the video (${r.statusCode}).');
        throw http.ClientException('Drive is busy (${r.statusCode})');
      } on http.ClientException {
        if (++fails > 6) rethrow;
      } on Exception catch (e) {
        if (e.toString().contains('refused') || ++fails > 6) rethrow;
      }
      // The network dropped: wait, ask Drive where it got to, go on from there.
      await Future.delayed(Duration(seconds: 2 * fails));
      final (at, v) = await _status(url, size, name);
      if (v != null) return v;
      start = at;
      progress(start / size);
    }
  }
}
