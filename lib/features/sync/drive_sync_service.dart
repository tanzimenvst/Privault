import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as dart_crypto;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/secrets.dart';
import '../../core/crypto/vault_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/secure_storage_service.dart';
import 'merge_engine.dart';

class DriveSyncResult {
  final bool success;
  final VaultMergeResult? mergeResult;
  final String? error;
  final bool notConfigured;

  const DriveSyncResult({
    required this.success,
    this.mergeResult,
    this.error,
    this.notConfigured = false,
  });
}

/// Option B: End-to-End Encrypted Google Drive Sync (`drive.appdata` hidden folder).
///
/// - Does NOT require Google Drive desktop app installed on Windows or Android.
/// - Uses standard OAuth 2.0 + PKCE over localhost loopback redirect.
/// - Only accesses Privault's own hidden `privault_cloud.privault` file.
class GoogleDriveSyncService {
  static const String cloudFileName = 'privault_cloud.privault';
  static const String _authEndpoint =
      'https://accounts.google.com/o/oauth2/v2/auth';
  static const String _tokenEndpoint = 'https://oauth2.googleapis.com/token';
  static const String _driveFilesApi =
      'https://www.googleapis.com/drive/v3/files';
  static const String _driveUploadApi =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const String _userInfoApi =
      'https://www.googleapis.com/oauth2/v2/userinfo';
  static const String _scopes =
      'https://www.googleapis.com/auth/drive.appdata https://www.googleapis.com/auth/userinfo.email';

  final SecureStorageService _storage;

  GoogleDriveSyncService(this._storage);

  Future<String> getEffectiveClientId() async {
    final stored = await _storage.getGoogleClientId();
    if (stored != null && stored.isNotEmpty) return stored;
    return AppSecrets.googleOAuthClientId;
  }

  Future<String> getEffectiveClientSecret() async {
    final stored = await _storage.getGoogleClientSecret();
    if (stored != null && stored.isNotEmpty) return stored;
    return AppSecrets.googleOAuthClientSecret;
  }

  Future<bool> isConnected() async {
    final refresh = await _storage.getGoogleRefreshToken();
    final access = await _storage.getGoogleAccessToken();
    return (refresh != null && refresh.isNotEmpty) ||
        (access != null && access.isNotEmpty);
  }

  Future<String?> connectedEmail() => _storage.getGoogleUserEmail();

  /// Runs interactive OAuth 2.0 PKCE browser sign-in flow and stores tokens securely.
  Future<String> connectAccount({
    String? overrideClientId,
    String? overrideClientSecret,
  }) async {
    final clientId = (overrideClientId?.trim().isNotEmpty == true)
        ? overrideClientId!.trim()
        : await getEffectiveClientId();
    final clientSecret = (overrideClientSecret?.trim().isNotEmpty == true)
        ? overrideClientSecret!.trim()
        : await getEffectiveClientSecret();

    if (clientId.isEmpty) {
      throw Exception(
        'Please enter your Google OAuth Client ID first in Google Drive settings.',
      );
    }

    if (overrideClientId != null && overrideClientId.trim().isNotEmpty) {
      await _storage.saveGoogleOAuthConfig(
        clientId: clientId,
        clientSecret: clientSecret,
      );
    }

    // Generate PKCE verifier & S256 challenge
    final verifier = base64UrlEncode(VaultCrypto.randomBytes(32))
        .replaceAll('=', '');
    final challenge = base64UrlEncode(
      dart_crypto.sha256.convert(utf8.encode(verifier)).bytes,
    ).replaceAll('=', '');
    final state = base64UrlEncode(VaultCrypto.randomBytes(16))
        .replaceAll('=', '');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';

    try {
      final authUri = Uri.parse(_authEndpoint).replace(queryParameters: {
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': _scopes,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'access_type': 'offline',
        'prompt': 'consent',
        'state': state,
      });

      final launched = await launchUrl(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw Exception('Could not open browser for Google Sign-In.');
      }

      final completer = Completer<String>();
      late final StreamSubscription<HttpRequest> sub;
      sub = server.listen((request) async {
        if (request.uri.path != '/callback') {
          request.response
            ..statusCode = 404
            ..write('Not Found');
          await request.response.close();
          return;
        }
        final params = request.uri.queryParameters;
        final returnedState = params['state'];
        final error = params['error'];
        final code = params['code'];

        request.response.headers.contentType = ContentType.html;
        if (error != null || code == null || returnedState != state) {
          request.response.write(
            '<html><body style="font-family:sans-serif;text-align:center;padding:48px;">'
            '<h2>Privault Sign-In Cancelled</h2>'
            '<p>You can close this browser tab and return to Privault.</p>'
            '</body></html>',
          );
          await request.response.close();
          if (!completer.isCompleted) {
            completer.completeError(
              Exception(error ?? 'Authorization cancelled or state mismatch.'),
            );
          }
        } else {
          request.response.write(
            '<html><body style="font-family:sans-serif;text-align:center;padding:48px;background:#0B2C5D;color:white;">'
            '<h2>Privault Connected to Google Drive</h2>'
            '<p>You can safely close this tab and return to Privault.</p>'
            '</body></html>',
          );
          await request.response.close();
          if (!completer.isCompleted) {
            completer.complete(code);
          }
        }
        await sub.cancel();
      });

      final authCode = await completer.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => throw TimeoutException('Google Sign-In timed out.'),
      );

      // Exchange authorization code for access + refresh tokens
      final body = <String, String>{
        'code': authCode,
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'grant_type': 'authorization_code',
        'code_verifier': verifier,
      };
      if (clientSecret.isNotEmpty) {
        body['client_secret'] = clientSecret;
      }

      final tokenResp = await http
          .post(Uri.parse(_tokenEndpoint), body: body)
          .timeout(const Duration(seconds: 20));
      if (tokenResp.statusCode != 200) {
        throw Exception('Google token exchange failed: ${tokenResp.body}');
      }

      final tokenJson = jsonDecode(tokenResp.body) as Map<String, dynamic>;
      final accessToken = tokenJson['access_token'] as String;
      final refreshToken = tokenJson['refresh_token'] as String?;
      final expiresIn = (tokenJson['expires_in'] as int?) ?? 3600;
      final expiresAt =
          DateTime.now().toUtc().add(Duration(seconds: expiresIn - 60));

      final email = await _fetchUserEmail(accessToken);
      await _storage.saveGoogleTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresAt: expiresAt,
        email: email,
      );
      return email ?? 'Connected Google Account';
    } finally {
      await server.close(force: true);
    }
  }

  Future<void> disconnect() => _storage.clearGoogleTokens();

  Future<String?> _getValidAccessToken() async {
    final access = await _storage.getGoogleAccessToken();
    final expiry = await _storage.getGoogleTokenExpiry();
    if (access != null &&
        access.isNotEmpty &&
        expiry != null &&
        expiry.isAfter(DateTime.now().toUtc())) {
      return access;
    }

    final refresh = await _storage.getGoogleRefreshToken();
    final clientId = await getEffectiveClientId();
    final clientSecret = await getEffectiveClientSecret();
    if (refresh == null || refresh.isEmpty || clientId.isEmpty) {
      return null;
    }

    final body = <String, String>{
      'client_id': clientId,
      'refresh_token': refresh,
      'grant_type': 'refresh_token',
    };
    if (clientSecret.isNotEmpty) {
      body['client_secret'] = clientSecret;
    }

    final resp = await http
        .post(Uri.parse(_tokenEndpoint), body: body)
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      return null;
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final newAccess = json['access_token'] as String?;
    final expiresIn = (json['expires_in'] as int?) ?? 3600;
    if (newAccess == null || newAccess.isEmpty) return null;

    await _storage.saveGoogleTokens(
      accessToken: newAccess,
      refreshToken: refresh,
      expiresAt: DateTime.now().toUtc().add(Duration(seconds: expiresIn - 60)),
    );
    return newAccess;
  }

  Future<String?> _fetchUserEmail(String accessToken) async {
    try {
      final resp = await http.get(
        Uri.parse(_userInfoApi),
        headers: {'Authorization': 'Bearer $accessToken'},
      ).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return data['email'] as String?;
      }
    } catch (_) {}
    return null;
  }

  /// Syncs local vault with Google Drive `appDataFolder` (`privault_cloud.privault`).
  Future<DriveSyncResult> syncWithDrive({
    required VaultData localVault,
    required String passphrase,
    DateTime? lastSyncedAt,
  }) async {
    if (!await isConnected()) {
      return const DriveSyncResult(
        success: false,
        notConfigured: true,
        error: 'Google Drive is not connected yet.',
      );
    }

    try {
      final token = await _getValidAccessToken();
      if (token == null) {
        return const DriveSyncResult(
          success: false,
          error: 'Google Drive session expired. Please reconnect in Settings.',
        );
      }

      final fileId = await _findCloudFileId(token);
      if (fileId == null) {
        // First upload: encrypt local vault and create hidden cloud file
        final encrypted = await VaultCrypto.encryptVault(
          vault: localVault,
          passphrase: passphrase,
        );
        await _createCloudFile(token, encrypted);
        return DriveSyncResult(
          success: true,
          mergeResult: VaultMergeResult(
            merged: localVault,
            addedFromRemote: 0,
            updatedFromRemote: 0,
            conflictCopiesCreated: 0,
            localChanged: false,
            remoteNeedsUpdate: false,
          ),
        );
      }

      // Download remote encrypted `.privault`
      final remoteBytes = await _downloadCloudFile(token, fileId);
      final remoteVault = await VaultCrypto.decryptVault(
        encryptedBytes: remoteBytes,
        passphrase: passphrase,
      );

      final mergeResult = VaultMerger.merge(
        local: localVault,
        remote: remoteVault,
        lastSyncedAt: lastSyncedAt,
      );

      if (mergeResult.remoteNeedsUpdate || mergeResult.conflictCopiesCreated > 0) {
        final updatedEncrypted = await VaultCrypto.encryptVault(
          vault: mergeResult.merged,
          passphrase: passphrase,
        );
        await _updateCloudFile(token, fileId, updatedEncrypted);
      }

      return DriveSyncResult(success: true, mergeResult: mergeResult);
    } on SocketException {
      return const DriveSyncResult(
        success: false,
        error: 'No internet connection.',
      );
    } on TimeoutException {
      return const DriveSyncResult(
        success: false,
        error: 'Google Drive sync timed out.',
      );
    } on VaultCryptoException catch (e) {
      return DriveSyncResult(
        success: false,
        error: 'Cloud vault decryption failed: ${e.message}',
      );
    } catch (e) {
      return DriveSyncResult(
        success: false,
        error: 'Google Drive sync error: $e',
      );
    }
  }

  Future<String?> _findCloudFileId(String token) async {
    final uri = Uri.parse(_driveFilesApi).replace(queryParameters: {
      'spaces': 'appDataFolder',
      'q': "name = '$cloudFileName' and trashed = false",
      'fields': 'files(id, name, modifiedTime)',
      'pageSize': '1',
    });
    final resp = await http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Failed to query Google Drive (${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final files = (data['files'] as List?) ?? const [];
    if (files.isEmpty) return null;
    return (files.first as Map<String, dynamic>)['id'] as String?;
  }

  Future<Uint8List> _downloadCloudFile(String token, String fileId) async {
    final uri = Uri.parse('$_driveFilesApi/$fileId?alt=media');
    final resp = await http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 25));
    if (resp.statusCode != 200) {
      throw Exception('Failed to download cloud vault (${resp.statusCode})');
    }
    return resp.bodyBytes;
  }

  Future<void> _createCloudFile(String token, Uint8List bytes) async {
    const boundary = 'privault_multipart_boundary_v1';
    final metadata = jsonEncode({
      'name': cloudFileName,
      'parents': ['appDataFolder'],
    });

    final body = BytesBuilder()
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'))
      ..add(utf8.encode(metadata))
      ..add(utf8.encode('\r\n--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/octet-stream\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final resp = await http
        .post(
          Uri.parse('$_driveUploadApi?uploadType=multipart'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'multipart/related; boundary=$boundary',
          },
          body: body.toBytes(),
        )
        .timeout(const Duration(seconds: 25));

    if (resp.statusCode != 200 && resp.statusCode != 201) {
      throw Exception('Failed to upload cloud vault (${resp.statusCode})');
    }
  }

  Future<void> _updateCloudFile(
    String token,
    String fileId,
    Uint8List bytes,
  ) async {
    final resp = await http
        .patch(
          Uri.parse('$_driveUploadApi/$fileId?uploadType=media'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/octet-stream',
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 25));
    if (resp.statusCode != 200) {
      throw Exception('Failed to update cloud vault (${resp.statusCode})');
    }
  }
}
