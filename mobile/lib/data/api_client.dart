import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../logic/models.dart';

/// Fallo al hablar con el backend. `network` distingue "no hay conexión" de
/// "el servidor respondió con un error", porque el mensaje al usuario cambia.
class ApiException implements Exception {
  const ApiException(this.message, {this.network = false});

  final String message;
  final bool network;

  @override
  String toString() => 'ApiException($message)';
}

/// Cliente HTTP del backend. Es el único sitio de la app que hace peticiones.
class ApiClient {
  ApiClient(
    this._http,
    this.baseUrl, {
    this.timeout = const Duration(seconds: 10),
  });

  final http.Client _http;
  final Uri baseUrl;
  final Duration timeout;

  static const _json = {'Content-Type': 'application/json'};

  Future<List<BatchResult>> syncBatch(List<LocalLap> laps) async {
    final body = jsonEncode({
      'laps': [
        for (final lap in laps)
          {
            'id': lap.id,
            'driver_id': lap.driverId,
            'track_id': lap.trackId,
            'lap_ms': lap.lapMs,
            'recorded_at': lap.recordedAt.toUtc().toIso8601String(),
          },
      ],
    });
    final response = await _send(() => _http.post(
          baseUrl.resolve('/sync/batch'),
          headers: _json,
          body: body,
        ));
    final results = (_decode(response)['results'] as List).cast<Map>();
    return [
      for (final r in results)
        BatchResult(
          id: r['id'] as String,
          status: BatchStatus.values.byName(r['status'] as String),
          reason: r['reason'] as String?,
        ),
    ];
  }

  Future<LeaderboardSnapshot> fetchLeaderboard(
    String trackId,
    DateTime? updatedAfter,
  ) async {
    final uri = baseUrl.resolve('/leaderboard').replace(queryParameters: {
      'track_id': trackId,
      if (updatedAfter != null)
        'updated_after': updatedAfter.toUtc().toIso8601String(),
    });
    final json = _decode(await _send(() => _http.get(uri)));
    return LeaderboardSnapshot(
      trackId: json['track_id'] as String,
      changed: json['changed'] as bool,
      serverTime: DateTime.parse(json['server_time'] as String),
      entries: [
        for (final e in (json['entries'] as List).cast<Map>())
          StandingEntry(
            position: e['position'] as int,
            driverId: e['driver_id'] as String,
            bestLapMs: e['best_lap_ms'] as int,
            points: e['points'] as int,
          ),
      ],
    );
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on SocketException catch (e) {
      throw ApiException('Sin conexión con el servidor (${e.message}).',
          network: true);
    } on TimeoutException {
      throw const ApiException('El servidor no respondió a tiempo.',
          network: true);
    } on http.ClientException catch (e) {
      throw ApiException('Sin conexión con el servidor (${e.message}).',
          network: true);
    }
    if (response.statusCode != 200) {
      throw ApiException(
          'El servidor respondió ${response.statusCode}: ${_errorMessage(response)}');
    }
    return response;
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } on FormatException {
      throw const ApiException('Respuesta del servidor no válida.');
    }
  }

  String _errorMessage(http.Response response) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      return (json['error'] as Map)['message'] as String;
    } catch (_) {
      return response.reasonPhrase ?? 'error desconocido';
    }
  }
}
