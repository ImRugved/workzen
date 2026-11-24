import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import '../utils/logger.dart';

/// Deletes a person's Firebase Authentication account. The client SDK can only
/// delete the signed-in user, so this calls the Identity Toolkit admin API with
/// the service account bundled in assets/service.json (the same one the push
/// notifications use).
class AuthAccountService {
  AuthAccountService._();

  static const List<String> _scopes = [
    'https://www.googleapis.com/auth/cloud-platform',
  ];

  /// true when the account is gone (also when it did not exist any more).
  static Future<bool> deleteAccount(String uid) async {
    final client = http.Client();
    try {
      final serviceAccount =
          jsonDecode(await rootBundle.loadString('assets/service.json'))
              as Map<String, dynamic>;
      final credentials = await obtainAccessCredentialsViaServiceAccount(
        ServiceAccountCredentials.fromJson(serviceAccount),
        _scopes,
        client,
      );

      final response = await client.post(
        Uri.parse(
          'https://identitytoolkit.googleapis.com/v1/projects/'
          '${serviceAccount['project_id']}/accounts:delete',
        ),
        headers: {
          'Authorization': 'Bearer ${credentials.accessToken.data}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'localId': uid}),
      );

      if (response.statusCode == 200) return true;
      // Already deleted
      if (response.body.contains('USER_NOT_FOUND')) return true;
      logDebug(
        'Auth account delete failed: ${response.statusCode} ${response.body}',
      );
      return false;
    } catch (e) {
      logDebug('Auth account delete error: $e');
      return false;
    } finally {
      client.close();
    }
  }
}
