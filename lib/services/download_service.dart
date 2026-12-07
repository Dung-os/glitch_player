import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'dart:io';

import 'app_settings.dart';

class DownloadService {
  static final DownloadService _instance = DownloadService._internal();

  factory DownloadService() => _instance;

  DownloadService._internal();

  /// Folder Jamendo downloads are written to.
  ///
  /// The user can override it in settings; if that folder cannot be created
  /// (removed drive, revoked permission) the app falls back to the sandboxed
  /// documents directory instead of failing the download.
  static Future<String> resolveDownloadDirectory() async {
    final String? custom = AppSettings.instance.downloadDirectory;
    if (custom != null) {
      try {
        final Directory directory = Directory(custom);
        if (!await directory.exists()) {
          await directory.create(recursive: true);
        }
        return directory.path;
      } catch (_) {
        // Fall through to the default location.
      }
    }
    final Directory documents = await getApplicationDocumentsDirectory();
    final Directory directory = Directory(p.join(documents.path, 'downloads'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory.path;
  }

  /// Download a track from Jamendo API
  /// Returns the local file path if successful, null otherwise
  static Future<String?> downloadTrackFromJamendo(
    String title,
    String artist,
    String clientId,
  ) async {
    try {
      // Build the search query
      final String searchQuery = '$title +$artist';
      final String url = 
          'https://api.jamendo.com/v3.0/tracks/?client_id=$clientId'
          '&format=json&limit=1&namesearch=$searchQuery';

      // Make the API request
      final http.Response response = await http.get(Uri.parse(url));
      
      if (response.statusCode != 200) {
        throw Exception('Failed to fetch track: HTTP ${response.statusCode}');
      }

      final Map<String, dynamic> data = json.decode(response.body);
      
      // Check if tracks were found
      if (data['tracks'] == null || (data['tracks'] as List).isEmpty) {
        throw Exception('No tracks found');
      }

      final List<dynamic> tracks = data['tracks'] as List<dynamic>;
      final Map<String, dynamic> track = tracks.first as Map<String, dynamic>;

      // Check if download is allowed
      if (!(track['audiodownload_allowed'] as bool? ?? false)) {
        throw Exception('Audio download is not allowed for this track');
      }

      final String audioUrl = track['audio'] as String? ?? '';
      if (audioUrl.isEmpty) {
        throw Exception('No audio URL found for the track');
      }

      // Download the audio file
      final http.Response audioResponse = await http.get(Uri.parse(audioUrl));
      
      if (audioResponse.statusCode != 200) {
        throw Exception('Failed to download audio: HTTP ${audioResponse.statusCode}');
      }

      // Get the downloads directory
      final String downloadsPath = await resolveDownloadDirectory();
      final Directory dir = Directory(downloadsPath);

      // Create the directory if it doesn't exist
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }

      // Create a safe filename
      final String safeTitle = title.replaceAll(RegExp(r'[<>:/"\\|?*]'), '_');
      final String safeArtist = artist.replaceAll(RegExp(r'[<>:/"\\|?*]'), '_');
      final String filename = '$safeArtist - $safeTitle.mp3';
      final String filePath = '${dir.path}/$filename';

      // Save the file
      final File file = File(filePath);
      await file.writeAsBytes(audioResponse.bodyBytes);

      return filePath;
    } catch (error) {
      throw Exception('Download failed: ${error.toString()}');
    }
  }
}