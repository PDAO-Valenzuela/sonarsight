import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:package_info_plus/package_info_plus.dart';

import '../config/app_env.dart';
import '../database/database_helper.dart';
import 'groq_gateway.dart';

enum ReportSubmitKind { submitted, queued, failed, rateLimited }

class ReportSubmitResult {
  const ReportSubmitResult(this.kind, {this.caseNumber});

  final ReportSubmitKind kind;
  final String? caseNumber;

  static const submitted = ReportSubmitResult(ReportSubmitKind.submitted);
  static const queued = ReportSubmitResult(ReportSubmitKind.queued);
  static const failed = ReportSubmitResult(ReportSubmitKind.failed);
  static const rateLimited = ReportSubmitResult(ReportSubmitKind.rateLimited);
}

class ReportRateLimitException implements Exception {}

class ReportService {
  ReportService._();

  static final ReportService instance = ReportService._();
  static const String successSpeech =
      'Report submitted successfully. PDAO has been alerted.';
  static const String _reportEndpoint = String.fromEnvironment(
    'SONARSIGHT_REPORT_URL',
  );
  static const String _supabaseUrlPrimary = String.fromEnvironment(
    'SONARSIGHT_SUPABASE_URL',
  );
  static const String _supabaseUrlFallback = String.fromEnvironment(
    'VITE_SUPABASE_URL',
  );
  static const String _supabaseAnonKeyPrimary = String.fromEnvironment(
    'SONARSIGHT_SUPABASE_ANON_KEY',
  );
  static const String _supabaseAnonKeyDefault = String.fromEnvironment(
    'VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY',
  );
  static const String _supabaseAnonKeyLegacy = String.fromEnvironment(
    'VITE_SUPABASE_PUBLISHABLE_KEY',
  );

  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();
  final math.Random _secureRandom = math.Random.secure();
  String? _cachedDeviceLabel;
  String? _cachedAppVersion;
  bool _retryInFlight = false;

  bool get isConfigured =>
      _activeReportEndpoint.isNotEmpty ||
      (_supabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty);

  String get _reportUrlFromEnv {
    final primary = envOrEmpty('SONARSIGHT_REPORT_URL');
    if (primary.isNotEmpty) return primary;
    return envOrEmpty('REPORT_URL');
  }

  String get _supabaseUrlFromEnv {
    final primary = envOrEmpty('SONARSIGHT_SUPABASE_URL');
    if (primary.isNotEmpty) return primary;
    return envOrEmpty('VITE_SUPABASE_URL');
  }

  String get _supabaseAnonKeyFromEnv {
    final primary = envOrEmpty('SONARSIGHT_SUPABASE_ANON_KEY');
    if (primary.isNotEmpty) return primary;
    final viteDefault = envOrEmpty('VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY');
    if (viteDefault.isNotEmpty) return viteDefault;
    return envOrEmpty('VITE_SUPABASE_PUBLISHABLE_KEY');
  }

  String get _activeReportEndpoint =>
      _reportUrlFromEnv.isNotEmpty ? _reportUrlFromEnv : _reportEndpoint;

  String get _supabaseUrl => _supabaseUrlFromEnv.isNotEmpty
      ? _supabaseUrlFromEnv
      : (_supabaseUrlPrimary.isNotEmpty
            ? _supabaseUrlPrimary
            : _supabaseUrlFallback);

  String get _supabaseAnonKey => _supabaseAnonKeyFromEnv.isNotEmpty
      ? _supabaseAnonKeyFromEnv
      : (_supabaseAnonKeyPrimary.isNotEmpty
            ? _supabaseAnonKeyPrimary
            : (_supabaseAnonKeyDefault.isNotEmpty
                  ? _supabaseAnonKeyDefault
                  : _supabaseAnonKeyLegacy));

  bool get _usesPublishableKey =>
      _supabaseAnonKey.startsWith('sb_publishable_');

  bool _isRateLimitResponse(http.Response response) {
    if (response.statusCode == 429) return true;
    return response.body.toLowerCase().contains('rate limit');
  }

  Future<ReportSubmitResult> submitOrQueue({
    required String userName,
    required String category,
    required String content,
    String? screen,
    String? userContext,
  }) async {
    final cleanContent = content.trim();
    if (cleanContent.isEmpty) {
      return ReportSubmitResult.failed;
    }
    if (!isConfigured) {
      debugPrint('[REPORT-SUBMIT] missing Supabase URL or anon key');
      return ReportSubmitResult.failed;
    }

    final normalizedCategory = await _resolveFeedbackCategory(
      requested: category,
      content: cleanContent,
    );
    final deviceLabel = await _getDeviceLabel();
    final appVersion = await _getAppVersion();
    final networkLabel = await _getNetworkLabel();
    final visionType = await _getVisionTypeLabel();

    final createdAt = DateTime.now().toUtc().toIso8601String();

    try {
      final success = await _submitToEndpoint(
        userName: userName,
        category: normalizedCategory,
        content: cleanContent,
        createdAt: createdAt,
        device: deviceLabel,
        appVersion: appVersion,
        screen: screen ?? 'Report Screen',
        userContext: userContext ?? 'Manual entry',
        network: networkLabel,
        visionType: visionType,
      );
      if (success) {
        return ReportSubmitResult.submitted;
      }
      debugPrint(
        '[REPORT-SUBMIT] server rejected the report — returning failed, '
        'not queued as offline',
      );
      return ReportSubmitResult.failed;
    } on ReportRateLimitException {
      return ReportSubmitResult.rateLimited;
    } on SocketException catch (e) {
      debugPrint('[REPORT-SUBMIT] network error, queueing: $e');
    } on TimeoutException catch (e) {
      debugPrint('[REPORT-SUBMIT] timeout, queueing: $e');
    } on http.ClientException catch (e) {
      debugPrint('[REPORT-SUBMIT] client error, queueing: $e');
    }

    await DatabaseHelper.instance.insertReportQueueItem(
      userName: userName,
      category: normalizedCategory,
      content: cleanContent,
      createdAt: createdAt,
      device: deviceLabel,
      appVersion: appVersion,
      screen: screen ?? 'Report Screen',
      userContext: userContext ?? 'Manual entry',
      network: networkLabel,
      visionType: visionType,
      syncStatus: 'pending',
    );
    return ReportSubmitResult.queued;
  }

  Future<void> retryQueuedReports() async {
    if (_retryInFlight) return;
    _retryInFlight = true;
    try {
      await _retryQueuedReports();
    } finally {
      _retryInFlight = false;
    }
  }

  Future<void> _retryQueuedReports() async {
    if (_activeReportEndpoint.isEmpty &&
        (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty)) {
      return;
    }
    final isOnline = await _hasInternetConnection();
    if (!isOnline) return;

    final pendingItems = await DatabaseHelper.instance
        .getPendingReportQueueItems();
    for (final item in pendingItems) {
      final id = (item['id'] as num?)?.toInt();
      if (id == null) continue;
      final kind = (item['queue_kind'] as String?)?.trim() ?? 'feedback';
      if (kind == 'counterfeit') {
        final sent = await _retryQueuedCounterfeit(item);
        if (sent) {
          await DatabaseHelper.instance.markReportQueueItemSynced(id);
        }
        continue;
      }

      final success = await _submitToEndpoint(
        userName: (item['user_name'] as String?) ?? 'User',
        category: _normalizeCategory(
          (item['category'] as String?) ?? 'General',
        ),
        content: (item['content'] as String?) ?? '',
        createdAt:
            (item['created_at'] as String?) ??
            DateTime.now().toUtc().toIso8601String(),
        device: (item['device'] as String?) ?? await _getDeviceLabel(),
        appVersion: (item['app_version'] as String?) ?? await _getAppVersion(),
        screen: (item['screen'] as String?) ?? 'Report Screen',
        userContext: (item['user_context'] as String?) ?? 'Manual entry',
        network: (item['network'] as String?) ?? await _getNetworkLabel(),
        visionType: _normalizeVisionTypeLabel(
          (item['vision_type'] as String?) ?? await _getVisionTypeLabel(),
        ),
      );

      if (success) {
        await DatabaseHelper.instance.markReportQueueItemSynced(id);
      }
    }
  }

  Future<bool> _retryQueuedCounterfeit(Map<String, dynamic> item) async {
    try {
      final raw =
          (item['payload_json'] as String?) ?? (item['content'] as String?) ?? '';
      if (raw.trim().isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final payload = Map<String, dynamic>.from(decoded);
      final isCorrection =
          ((payload['correction_of_case_number'] as String?) ?? '')
              .trim()
              .isNotEmpty;
      // Rows queued by older builds have no idempotency key; pin one (and a
      // case number) in the queue before sending so every later retry reuses it.
      final queueId = (item['id'] as num?)?.toInt();
      if (!isCorrection &&
          queueId != null &&
          ((payload['client_ref'] as String?) ?? '').isEmpty) {
        payload['client_ref'] = _newClientRef();
        payload['case_number'] ??= _newCaseNumber();
        await DatabaseHelper.instance.updateReportQueuePayload(
          queueId,
          jsonEncode(payload),
        );
      }
      final itemsRaw = payload['items'];
      final items = itemsRaw is List
          ? itemsRaw
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList()
          : <Map<String, dynamic>>[];
      Uint8List? jpeg;
      final encodedPhoto = (payload['evidence_jpeg_b64'] as String?) ?? '';
      if (encodedPhoto.isNotEmpty) {
        jpeg = Uint8List.fromList(base64Decode(encodedPhoto));
      }
      final result = await submitCounterfeitReport(
        items: items,
        selectedVenue: (payload['selected_venue'] as String?) ?? '',
        selectedLocation: (payload['selected_location'] as String?) ?? '',
        selectedBarangay: (payload['selected_barangay'] as String?) ?? '',
        selectedPlace: (payload['selected_place'] as String?) ?? '',
        voiceTranscript: (payload['voice_transcript'] as String?) ?? '',
        typedNotes: (payload['typed_notes'] as String?) ?? '',
        isAnonymous: payload['is_anonymous'] != false,
        reporterName: payload['reporter_name'] as String?,
        contactPhone: payload['contact_phone'] as String?,
        correctionOfCaseNumber: payload['correction_of_case_number'] as String?,
        selectedWhen: (payload['selected_when'] as String?) ?? '',
        evidenceJpeg: jpeg,
        clientRef: payload['client_ref'] as String?,
        caseNumber: payload['case_number'] as String?,
        queueIfOffline: false,
      );
      return result.kind == ReportSubmitKind.submitted;
    } catch (e) {
      debugPrint('[REPORT-QUEUE] counterfeit retry failed: $e');
      return false;
    }
  }

  Future<bool> _submitToEndpoint({
    required String userName,
    required String category,
    required String content,
    required String createdAt,
    required String device,
    required String appVersion,
    required String screen,
    required String userContext,
    required String network,
    String? visionType,
  }) async {
    if (_activeReportEndpoint.isNotEmpty) {
      return _submitToCustomEndpoint(
        userName: userName,
        category: category,
        content: content,
        createdAt: createdAt,
        device: device,
        appVersion: appVersion,
        screen: screen,
        userContext: userContext,
        network: network,
        visionType: visionType,
      );
    }

    return _submitToSupabase(
      userName: userName,
      category: category,
      content: content,
      createdAt: createdAt,
      device: device,
      appVersion: appVersion,
      screen: screen,
      userContext: userContext,
      network: network,
      visionType: visionType,
    );
  }

  Future<bool> _submitToCustomEndpoint({
    required String userName,
    required String category,
    required String content,
    required String createdAt,
    required String device,
    required String appVersion,
    required String screen,
    required String userContext,
    required String network,
    String? visionType,
  }) async {
    try {
      final uri = Uri.tryParse(_activeReportEndpoint);
      if (uri == null) return false;

      final response = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'user_name': userName,
              'category': category,
              'content': content,
              'created_at': createdAt,
              'device': device,
              'app_version': appVersion,
              'screen': screen,
              'user_context': userContext,
              'network': network,
              'vision_type': visionType,
            }),
          )
          .timeout(const Duration(seconds: 8));

      return response.statusCode >= 200 && response.statusCode < 300;
    } on SocketException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } on http.ClientException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  Future<ReportSubmitResult> submitCounterfeitReport({
    required List<Map<String, dynamic>> items,
    String selectedVenue = '',
    String selectedLocation = '',
    String selectedBarangay = '',
    String selectedPlace = '',
    String voiceTranscript = '',
    String typedNotes = '',
    bool isAnonymous = true,
    String? reporterName,
    String? contactPhone,
    String? correctionOfCaseNumber,
    String selectedWhen = '',
    Uint8List? evidenceJpeg,
    String? clientRef,
    String? caseNumber,
    bool queueIfOffline = true,
  }) async {
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
      debugPrint('[REPORT-SUBMIT-RESULT] missing Supabase URL or anon key');
      return ReportSubmitResult.failed;
    }

    final normalizedItems = _normalizeCounterfeitItems(items);
    if (normalizedItems.isEmpty) {
      debugPrint(
        '[REPORT-SUBMIT-RESULT] no valid denomination items in payload',
      );
      return ReportSubmitResult.failed;
    }

    final originalCase = (correctionOfCaseNumber ?? '').trim();
    final isCorrection = originalCase.isNotEmpty;
    // One key per report for its whole life (first send + every queued retry),
    // so the server can recognise a replay whose first response was lost.
    final reportRef = (clientRef ?? '').trim().isNotEmpty
        ? clientRef!.trim()
        : _newClientRef();
    var activeCaseNumber = isCorrection
        ? originalCase
        : ((caseNumber ?? '').trim().isNotEmpty
              ? caseNumber!.trim()
              : _newCaseNumber());

    try {
      final baseUrl = _supabaseUrl.endsWith('/')
          ? _supabaseUrl.substring(0, _supabaseUrl.length - 1)
          : _supabaseUrl;
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'apikey': _supabaseAnonKey,
      };
      if (!_usesPublishableKey) {
        headers['Authorization'] = 'Bearer $_supabaseAnonKey';
      }

      normalizedItems.sort((a, b) {
        final denomCmp = (b['denomination'] as int).compareTo(
          a['denomination'] as int,
        );
        if (denomCmp != 0) return denomCmp;
        return (b['quantity'] as int).compareTo(a['quantity'] as int);
      });
      final primaryDenomination = normalizedItems.first['denomination'] as int;
      final now = DateTime.now();
      var photoUrl = await _uploadEvidenceJpeg(
        jpegBytes: evidenceJpeg,
        caseNumber: activeCaseNumber,
      );
      final resolvedVenue = selectedVenue.trim().isNotEmpty
          ? selectedVenue.trim()
          : selectedLocation.trim();
      final modeTag = isAnonymous ? '[Mode: Anonymous]' : '[Mode: Assistance]';
      final venueTag =
          '[Venue: ${resolvedVenue.isNotEmpty ? resolvedVenue : "Not specified"}]';
      final place = selectedPlace.trim();
      final placeTag = place.isEmpty ? '' : '[Place: $place]';
      final whenLabel = selectedWhen.trim();
      final whenTag = whenLabel.isEmpty ? '' : '[When: $whenLabel]';
      final photoTag = (photoUrl == null || photoUrl.isEmpty)
          ? ''
          : '[Photo: $photoUrl]';
      final correctionTag = isCorrection
          ? '[Updated: ${now.toUtc().toIso8601String()}]'
          : '';
      final includeMetadata =
          await DatabaseHelper.instance.getPermissionPrivacyConsentAccepted();
      final visionType = includeMetadata ? await _getVisionTypeLabel() : null;
      final visionTag = includeMetadata
          ? '[Vision: ${visionType ?? "Not provided"}]'
          : '';
      final contactTag = isAnonymous
          ? '[Callback: N/A]'
          : '[Callback: ${reporterName ?? "PWD Reporter"} - ${contactPhone ?? "N/A"}]';
      final spoken = voiceTranscript.trim();
      final notes = typedNotes.trim();
      final cleanNarrative = notes.isNotEmpty
          ? notes
          : (spoken.isNotEmpty
                ? spoken
                : 'Questioned currency reported via mobile intake.');
      final selectedCounts = <int, int>{};
      for (final item in normalizedItems) {
        final denom = item['denomination'] as int;
        final qty = item['quantity'] as int;
        selectedCounts[denom] = (selectedCounts[denom] ?? 0) + qty;
      }
      final itemsTag =
          '[Items: ${selectedCounts.entries.map((e) => '${e.key}x${e.value}').join(', ')}]';
      final reason = _truncateText(
        '$venueTag$placeTag$whenTag$photoTag $modeTag$correctionTag$itemsTag $visionTag $contactTag Narrative:$cleanNarrative',
        4000,
      );
      final barangay = selectedBarangay.trim().isNotEmpty
          ? selectedBarangay.trim()
          : 'Hindi alam';
      final payload = <String, dynamic>{
        'p_case_number': activeCaseNumber,
        'p_denomination': primaryDenomination,
        'p_barangay': barangay,
        'p_suspected_reason': reason,
        'p_is_anonymous': isAnonymous,
        'p_venue_type': _truncateOptionalText(resolvedVenue, 80),
        'p_source_location': _truncateOptionalText(place, 120),
        'p_incident_when': _truncateOptionalText(whenLabel, 80),
        'p_bill_photo_url': _safePhotoUrl(photoUrl),
        'p_vision_type': _truncateOptionalText(visionType ?? '', 80),
        'p_reporter_name': isAnonymous
            ? null
            : _truncateOptionalText(reporterName ?? '', 80),
        'p_contact_phone': isAnonymous
            ? null
            : _truncateOptionalText(contactPhone ?? '', 32),
        'p_instrument_type': _allowedInstrumentType(
          (normalizedItems.first['instrument_type'] as String?) ?? 'note',
        ),
        'p_items_json': normalizedItems,
        'p_narrative': _truncateOptionalText(cleanNarrative, 2000),
        if (!isCorrection) 'p_client_ref': reportRef,
      };

      Future<http.Response> postRpc(
        String functionName,
        Map<String, dynamic> body,
      ) {
        final uri = Uri.parse('$baseUrl/rest/v1/rpc/$functionName');
        if (kDebugMode) {
          debugPrint('[REPORT-SUBMIT-DISPATCH] POST $uri');
        }
        return http
            .post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 10));
      }

      final rpcName = isCorrection
          ? 'correct_counterfeit_report'
          : 'submit_counterfeit_report';
      var response = await postRpc(rpcName, payload);

      if ((response.statusCode == 401 || response.statusCode == 403) &&
          !headers.containsKey('Authorization')) {
        headers['Authorization'] = 'Bearer $_supabaseAnonKey';
        response = await postRpc(rpcName, payload);
      }

      bool isMissingFunction(http.Response r) =>
          (r.statusCode == 404 || r.statusCode == 400) &&
          (r.body.contains('PGRST202') ||
              r.body.contains('Could not find the function'));

      // Server not yet migrated for p_client_ref: keep the full payload.
      if (!isCorrection && isMissingFunction(response)) {
        payload.remove('p_client_ref');
        response = await postRpc(rpcName, payload);
      }

      // Older RPC signatures omit optional args; retry the required args only.
      if (response.statusCode == 404 || response.statusCode == 400) {
        final body = response.body;
        if (isMissingFunction(response)) {
          if (isCorrection) {
            debugPrint(
              '[REPORT-SUBMIT-RESULT] correct_counterfeit_report missing — '
              'not inserting a second case',
            );
          } else {
            final fallback = <String, dynamic>{
              'p_case_number': activeCaseNumber,
              'p_denomination': primaryDenomination,
              'p_barangay': barangay,
              'p_suspected_reason': reason,
            };
            response = await postRpc('submit_counterfeit_report', fallback);
          }
        } else if (isCorrection && body.contains('case not found')) {
          debugPrint(
            '[REPORT-SUBMIT-RESULT] correction target missing — not creating '
            'a second case',
          );
        }
      }

      if (!isCorrection) {
        var attempt = 0;
        while (_isDuplicateCaseError(response) && attempt < 3) {
          attempt += 1;
          activeCaseNumber = _newCaseNumber();
          photoUrl = await _uploadEvidenceJpeg(
            jpegBytes: evidenceJpeg,
            caseNumber: activeCaseNumber,
          );
          payload['p_case_number'] = activeCaseNumber;
          payload['p_bill_photo_url'] = _safePhotoUrl(photoUrl);
          response = await postRpc('submit_counterfeit_report', payload);
        }
      }

      if (kDebugMode) {
        debugPrint(
          '[REPORT-SUBMIT-RESULT] HTTP Status: ${response.statusCode} '
          'body=${response.body}',
        );
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        // A replayed report gets back the case number stored on first insert.
        return ReportSubmitResult(
          ReportSubmitKind.submitted,
          caseNumber:
              _caseNumberFromRpcBody(response.body) ?? activeCaseNumber,
        );
      }
      if (_isRateLimitResponse(response)) {
        return ReportSubmitResult.rateLimited;
      }
      return ReportSubmitResult.failed;
    } on SocketException catch (e) {
      debugPrint('[REPORT-SUBMIT-RESULT] network error, queueing: $e');
    } on TimeoutException catch (e) {
      debugPrint('[REPORT-SUBMIT-RESULT] timeout, queueing: $e');
    } on http.ClientException catch (e) {
      debugPrint('[REPORT-SUBMIT-RESULT] client error, queueing: $e');
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('[REPORT-SUBMIT-RESULT] exception: $e\n$st');
      }
      return ReportSubmitResult.failed;
    }

    if (!queueIfOffline) return ReportSubmitResult.failed;
    await _queueCounterfeitReport(
      items: normalizedItems,
      selectedVenue: selectedVenue,
      selectedLocation: selectedLocation,
      selectedBarangay: selectedBarangay,
      selectedPlace: selectedPlace,
      voiceTranscript: voiceTranscript,
      typedNotes: typedNotes,
      isAnonymous: isAnonymous,
      reporterName: reporterName,
      contactPhone: contactPhone,
      correctionOfCaseNumber: correctionOfCaseNumber,
      selectedWhen: selectedWhen,
      evidenceJpeg: evidenceJpeg,
      caseNumber: isCorrection ? null : activeCaseNumber,
      clientRef: isCorrection ? null : reportRef,
    );
    return ReportSubmitResult.queued;
  }

  /// Random RFC 4122 v4 UUID used as the submission idempotency key.
  String _newClientRef() {
    final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  String? _caseNumberFromRpcBody(String body) {
    try {
      final decoded = jsonDecode(body);
      final row = decoded is List && decoded.isNotEmpty ? decoded.first : decoded;
      if (row is Map) {
        final value = '${row['case_number'] ?? ''}'.trim();
        if (value.isNotEmpty) return value;
      }
    } catch (_) {
      // Older servers return only the id.
    }
    return null;
  }

  String _newCaseNumber() {
    final now = DateTime.now();
    final randomSuffix = now.microsecondsSinceEpoch
        .toRadixString(36)
        .toUpperCase();
    final shortSuffix = randomSuffix.length > 6
        ? randomSuffix.substring(randomSuffix.length - 6)
        : randomSuffix.padLeft(6, '0');
    return 'CSR-${now.year}-VAL-$shortSuffix';
  }

  bool _isDuplicateCaseError(http.Response response) {
    if (response.statusCode == 409) return true;
    final body = response.body.toLowerCase();
    return body.contains('23505') ||
        body.contains('duplicate') ||
        body.contains('unique');
  }

  Future<void> _queueCounterfeitReport({
    required List<Map<String, dynamic>> items,
    required String selectedVenue,
    required String selectedLocation,
    required String selectedBarangay,
    required String selectedPlace,
    required String voiceTranscript,
    required String typedNotes,
    required bool isAnonymous,
    String? reporterName,
    String? contactPhone,
    String? correctionOfCaseNumber,
    required String selectedWhen,
    Uint8List? evidenceJpeg,
    String? caseNumber,
    String? clientRef,
  }) async {
    final payload = <String, dynamic>{
      'items': items,
      'case_number': ?caseNumber,
      'client_ref': ?clientRef,
      'selected_venue': selectedVenue,
      'selected_location': selectedLocation,
      'selected_barangay': selectedBarangay,
      'selected_place': selectedPlace,
      'voice_transcript': voiceTranscript,
      'typed_notes': typedNotes,
      'is_anonymous': isAnonymous,
      'reporter_name': reporterName,
      'contact_phone': contactPhone,
      'correction_of_case_number': correctionOfCaseNumber,
      'selected_when': selectedWhen,
      if (evidenceJpeg != null && evidenceJpeg.isNotEmpty)
        'evidence_jpeg_b64': base64Encode(evidenceJpeg),
    };
    await DatabaseHelper.instance.insertReportQueueItem(
      userName: reporterName?.trim().isNotEmpty == true
          ? reporterName!.trim()
          : 'User',
      category: 'counterfeit',
      content: 'Queued questioned-currency report',
      createdAt: DateTime.now().toUtc().toIso8601String(),
      queueKind: 'counterfeit',
      payloadJson: jsonEncode(payload),
    );
  }

  Future<String?> _uploadEvidenceJpeg({
    required Uint8List? jpegBytes,
    required String caseNumber,
  }) async {
    if (jpegBytes == null || jpegBytes.isEmpty) return null;
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) return null;
    final compressed = _compressEvidenceJpeg(jpegBytes);
    if (compressed == null || compressed.isEmpty) return null;

    final baseUrl = _supabaseUrl.endsWith('/')
        ? _supabaseUrl.substring(0, _supabaseUrl.length - 1)
        : _supabaseUrl;
    final objectPath =
        'counterfeit/$caseNumber-${DateTime.now().microsecondsSinceEpoch}.jpg';
    final uri = Uri.parse(
      '$baseUrl/storage/v1/object/report-evidence/$objectPath',
    );
    final headers = <String, String>{
      'apikey': _supabaseAnonKey,
      'Authorization': 'Bearer $_supabaseAnonKey',
      'Content-Type': 'image/jpeg',
      'x-upsert': 'false',
    };
    try {
      final response = await http
          .post(uri, headers: headers, body: compressed)
          .timeout(const Duration(seconds: 20));
      debugPrint(
        '[REPORT-PHOTO] upload status=${response.statusCode} '
        'bytes=${compressed.length}',
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      return '$baseUrl/storage/v1/object/public/report-evidence/$objectPath';
    } catch (e) {
      debugPrint('[REPORT-PHOTO] upload failed: $e');
      return null;
    }
  }

  Uint8List? _compressEvidenceJpeg(Uint8List raw) {
    try {
      final decoded = img.decodeImage(raw);
      if (decoded == null) return raw.length <= 350000 ? raw : null;
      var work = decoded;
      if (work.width > 1280) {
        work = img.copyResize(work, width: 1280);
      }
      var quality = 70;
      var out = Uint8List.fromList(img.encodeJpg(work, quality: quality));
      while (out.length > 350000 && quality > 40) {
        quality -= 10;
        out = Uint8List.fromList(img.encodeJpg(work, quality: quality));
      }
      return out;
    } catch (e) {
      debugPrint('[REPORT-PHOTO] compress failed: $e');
      return raw.length <= 350000 ? raw : null;
    }
  }

  List<Map<String, dynamic>> _normalizeCounterfeitItems(
    List<Map<String, dynamic>> items,
  ) {
    final merged = <String, Map<String, dynamic>>{};
    for (final raw in items) {
      final denomination = (raw['denomination'] as num?)?.toInt();
      final quantity = (raw['quantity'] as num?)?.toInt() ?? 0;
      final typeRaw = '${raw['instrument_type'] ?? raw['kind'] ?? 'note'}'
          .trim()
          .toLowerCase();
      final instrumentType = typeRaw == 'coin' ? 'coin' : 'note';
      if (denomination == null || denomination <= 0 || quantity <= 0) {
        continue;
      }
      final key = '$denomination|$instrumentType';
      final existing = merged[key];
      if (existing == null) {
        merged[key] = {
          'denomination': denomination,
          'instrument_type': instrumentType,
          'quantity': quantity,
        };
      } else {
        existing['quantity'] = (existing['quantity'] as int) + quantity;
      }
    }
    return merged.values.toList();
  }

  Future<bool> _submitToSupabase({
    required String userName,
    required String category,
    required String content,
    required String createdAt,
    required String device,
    required String appVersion,
    required String screen,
    required String userContext,
    required String network,
    String? visionType,
  }) async {
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
      debugPrint('[REPORT-SUBMIT] missing Supabase URL or anon key');
      return false;
    }

    try {
      final baseUrl = _supabaseUrl.endsWith('/')
          ? _supabaseUrl.substring(0, _supabaseUrl.length - 1)
          : _supabaseUrl;
      final rpcUri = Uri.parse('$baseUrl/rest/v1/rpc/submit_user_report');
      debugPrint('Supabase base URL for report submit: $baseUrl');
      final sourceRef = _truncateText(
        userName.trim().isEmpty ? 'User' : userName.trim(),
        80,
      );
      final normalizedCategory = _normalizeCategory(category);
      final reportText = _truncateText(content.trim(), 2000);
      final deviceText = _truncateOptionalText(device, 120);
      final appVersionText = _truncateOptionalText(appVersion, 40);
      final screenText = _truncateOptionalText(screen, 80);
      final userContextText = _truncateOptionalText(userContext, 120);
      final networkText = _truncateOptionalText(network, 40);
      final visionTypeText = _truncateOptionalText(
        _normalizeVisionTypeLabel(visionType) ?? '',
        40,
      );

      final rpcPayload = <String, dynamic>{
        'p_source_ref': sourceRef,
        'p_category': normalizedCategory,
        'p_report_text': reportText,
        'p_device': deviceText,
        'p_app_version': appVersionText,
        'p_screen': screenText,
        'p_user_context': userContextText,
        'p_network': networkText,
        'p_vision_type': visionTypeText,
      };

      final headers = <String, String>{
        'Content-Type': 'application/json',
        'apikey': _supabaseAnonKey,
        'Prefer': 'return=representation',
      };

      // Legacy JWT anon keys can be used as Bearer tokens, publishable keys should not.
      if (!_usesPublishableKey) {
        headers['Authorization'] = 'Bearer $_supabaseAnonKey';
      }

      debugPrint(
        'Submitting report payload lengths: '
        'source_ref=${sourceRef.length}, '
        'report_text=${reportText.length}, '
        'device=${deviceText?.length ?? 0}, '
        'app_version=${appVersionText?.length ?? 0}, '
        'screen=${screenText?.length ?? 0}, '
        'user_context=${userContextText?.length ?? 0}, '
        'network=${networkText?.length ?? 0}, '
        'vision_type=${visionTypeText?.length ?? 0}, '
        'keyType=${_usesPublishableKey ? 'publishable' : 'legacy_jwt'}',
      );

      Future<http.Response> postRpc() => http
          .post(rpcUri, headers: headers, body: jsonEncode(rpcPayload))
          .timeout(const Duration(seconds: 8));

      var finalResponse = await postRpc();

      // Publishable keys omit Bearer on the first try; retry like counterfeit.
      if ((finalResponse.statusCode == 401 ||
              finalResponse.statusCode == 403) &&
          !headers.containsKey('Authorization')) {
        headers['Authorization'] = 'Bearer $_supabaseAnonKey';
        finalResponse = await postRpc();
      }

      if (finalResponse.statusCode == 404) {
        debugPrint(
          'Supabase RPC not found at $baseUrl/rest/v1/rpc/submit_user_report. '
          'Ensure function is created in this same Supabase project.',
        );
      }

      if (finalResponse.statusCode >= 500) {
        throw TimeoutException('server ${finalResponse.statusCode}');
      }
      if (finalResponse.statusCode < 200 || finalResponse.statusCode >= 300) {
        debugPrint(
          'Supabase report RPC failed (${finalResponse.statusCode}): ${finalResponse.body}',
        );
        if (_isRateLimitResponse(finalResponse)) {
          throw ReportRateLimitException();
        }
        return false;
      }

      String? reportId;
      if (finalResponse.body.isNotEmpty) {
        try {
          final decoded = jsonDecode(finalResponse.body);
          if (decoded is List && decoded.isNotEmpty) {
            final id = decoded.first['id'];
            if (id is String && id.isNotEmpty) {
              reportId = id;
            }
          }
        } catch (_) {}
      }

      if (reportId != null) {
        await _triggerSentimentAnalysis(reportId);
      }

      return true;
    } on SocketException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } on http.ClientException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  Future<void> _triggerSentimentAnalysis(String reportId) async {
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) return;

    final baseUrl = _supabaseUrl.endsWith('/')
        ? _supabaseUrl.substring(0, _supabaseUrl.length - 1)
        : _supabaseUrl;
    final uri = Uri.parse('$baseUrl/functions/v1/analyze-sentiment');

    try {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'apikey': _supabaseAnonKey,
      };
      if (!_usesPublishableKey) {
        headers['Authorization'] = 'Bearer $_supabaseAnonKey';
      }

      await http
          .post(
            uri,
            headers: headers,
            body: jsonEncode({'report_id': reportId}),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  /// Web `user_reports.category` is one of: bug, suggestion, usability, general.
  /// Sentiment is filled after insert (edge function + dashboard). Category is
  /// classified the same way: AI first, then a keyword fallback.
  Future<String> _resolveFeedbackCategory({
    required String requested,
    required String content,
  }) async {
    final normalizedRequest = requested.trim().toLowerCase();
    if (normalizedRequest.isNotEmpty && normalizedRequest != 'auto') {
      return _normalizeCategory(requested);
    }
    final fromAi = await _classifyFeedbackCategory(content);
    if (fromAi != null) return fromAi;
    return _heuristicFeedbackCategory(content);
  }

  Future<String?> _classifyFeedbackCategory(String content) async {
    if (!GroqGateway.canCall) return null;
    try {
      final response = await GroqGateway.chatCompletions(
        {
          'model': 'openai/gpt-oss-20b',
          'temperature': 0,
          'max_tokens': 8,
          'messages': [
            {
              'role': 'system',
              'content':
                  'Classify app feedback into exactly one label: '
                  'bug, suggestion, usability, or general. '
                  'bug = crash, error, broken feature. '
                  'suggestion = new idea or improvement. '
                  'usability = hard to use, TalkBack, buttons, layout. '
                  'general = anything else. Reply with only the label.',
            },
            {'role': 'user', 'content': content},
          ],
        },
        purpose: 'classify',
        timeout: const Duration(seconds: 6),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(response.body);
      final choices = decoded is Map ? decoded['choices'] : null;
      if (choices is! List || choices.isEmpty) return null;
      final message = choices.first is Map ? choices.first['message'] : null;
      final raw = message is Map ? '${message['content'] ?? ''}' : '';
      return _normalizeCategory(raw);
    } catch (_) {
      return null;
    }
  }

  /// Cleans messy Taglish speech-to-text for report narratives when online.
  /// Returns [raw] unchanged if offline / no key / AI fails.
  Future<String> cleanupDictationTranscript(String raw) async {
    final text = raw.trim();
    if (text.length < 12) return text;
    if (!GroqGateway.canCall) return text;

    try {
      final connectivity = await Connectivity().checkConnectivity();
      final offline = connectivity.every((r) => r == ConnectivityResult.none);
      if (offline) return text;
    } catch (_) {
      return text;
    }

    try {
      final response = await GroqGateway.chatCompletions(
        {
          'model': 'openai/gpt-oss-20b',
          'temperature': 0.1,
          'max_tokens': 1024,
          'messages': [
            {
              'role': 'system',
              'content':
                  'You clean messy Filipino/Taglish speech-to-text for a '
                  'currency counterfeit or app feedback report. '
                  'Fix obvious STT errors. Keep EVERY fact, name, amount, '
                  'date, and place. Do not summarize or shorten. '
                  'Remove command leftovers like "submit mo na". '
                  'Reply with ONLY the cleaned text — no quotes, no explanation.',
            },
            {'role': 'user', 'content': text},
          ],
        },
        purpose: 'cleanup',
        timeout: const Duration(seconds: 8),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return text;
      }
      final decoded = jsonDecode(response.body);
      final choices = decoded is Map ? decoded['choices'] : null;
      if (choices is! List || choices.isEmpty) return text;
      final message = choices.first is Map ? choices.first['message'] : null;
      final cleaned = (message is Map ? '${message['content'] ?? ''}' : '')
          .trim();
      if (cleaned.isEmpty || cleaned.length < 3) return text;
      // Reject if model returned commentary instead of cleaned dictation.
      if (cleaned.toLowerCase().startsWith('here') ||
          cleaned.toLowerCase().startsWith('cleaned')) {
        return text;
      }
      // A much shorter rewrite almost always dropped the tail of the story.
      if (cleaned.length < (text.length * 0.7).round()) {
        return text;
      }
      return cleaned;
    } catch (_) {
      return text;
    }
  }

  String _heuristicFeedbackCategory(String content) {
    final text = content.toLowerCase();
    if (RegExp(
      r'\b(bug|crash|error|ayaw gumana|hindi gumagana|broken|freeze|force close)\b',
    ).hasMatch(text)) {
      return 'bug';
    }
    if (RegExp(
      r'\b(suggest|suggestion|feature|sana|dapat|improve|add)\b',
    ).hasMatch(text)) {
      return 'suggestion';
    }
    if (RegExp(
      r'\b(usability|talkback|button|hirap|confusing|layout|font|hindi mahanap)\b',
    ).hasMatch(text)) {
      return 'usability';
    }
    return 'general';
  }

  String _normalizeCategory(String category) {
    final normalized = category.trim().toLowerCase();
    if (normalized.contains('bug')) return 'bug';
    if (normalized.contains('suggest')) return 'suggestion';
    if (normalized.contains('access')) return 'usability';
    if (normalized.contains('usability')) return 'usability';
    if (normalized.contains('performance')) return 'general';
    if (normalized.contains('other')) return 'general';
    if (normalized.contains('auto')) return 'general';
    if (normalized.contains('general')) return 'general';
    return 'general';
  }

  Future<String?> _getVisionTypeLabel() async {
    try {
      final raw = await DatabaseHelper.instance.getVisionType();
      return _normalizeVisionTypeLabel(raw);
    } catch (_) {
      return null;
    }
  }

  /// Maps stored vision preference to admin-friendly labels.
  String? _normalizeVisionTypeLabel(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return null;
    final lower = value.toLowerCase();
    if (lower.contains('total') || lower == 'blind') {
      return 'Totally Blind';
    }
    if (lower.contains('partial') || lower.contains('low vision')) {
      return 'Low Vision';
    }
    if (lower.contains('prefer') || lower.contains('undisclosed')) {
      return 'Prefer not to say';
    }
    return value;
  }

  Future<bool> _hasInternetConnection() async {
    try {
      final connectivityResults = await Connectivity().checkConnectivity();
      // An empty list is "unknown", not offline. Trying the request is safer
      // than telling the user they have no internet.
      if (connectivityResults.isEmpty) return true;
      return connectivityResults.any(
        (result) => result != ConnectivityResult.none,
      );
    } catch (_) {
      return true;
    }
  }

  Future<String> _getAppVersion() async {
    if (_cachedAppVersion != null) return _cachedAppVersion!;

    try {
      final info = await PackageInfo.fromPlatform();
      final version = info.version.trim();
      final build = info.buildNumber.trim();
      _cachedAppVersion = build.isEmpty ? version : '$version+$build';
    } catch (_) {
      _cachedAppVersion = 'Unknown';
    }

    return _cachedAppVersion!;
  }

  Future<String> _getDeviceLabel() async {
    if (_cachedDeviceLabel != null) return _cachedDeviceLabel!;

    try {
      if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        final manufacturer = info.manufacturer.trim();
        final model = info.model.trim();
        _cachedDeviceLabel = [
          manufacturer,
          model,
        ].where((p) => p.isNotEmpty).join(' ');
      } else if (Platform.isIOS) {
        final info = await _deviceInfo.iosInfo;
        final name = info.name.trim();
        final model = info.model.trim();
        final system = info.systemVersion.trim();
        _cachedDeviceLabel = [
          name,
          model,
          system,
        ].where((p) => p.isNotEmpty).join(' ');
      } else {
        _cachedDeviceLabel = 'Unknown';
      }
    } catch (_) {
      _cachedDeviceLabel = 'Unknown';
    }

    return _cachedDeviceLabel!.isEmpty ? 'Unknown' : _cachedDeviceLabel!;
  }

  Future<String> _getNetworkLabel() async {
    final connectivityResults = await Connectivity().checkConnectivity();
    if (connectivityResults.isEmpty) return 'Offline';

    final labels = <String>{};
    for (final result in connectivityResults) {
      switch (result) {
        case ConnectivityResult.wifi:
          labels.add('Wifi');
          break;
        case ConnectivityResult.mobile:
          labels.add('Cellular');
          break;
        case ConnectivityResult.ethernet:
          labels.add('Ethernet');
          break;
        case ConnectivityResult.bluetooth:
          labels.add('Bluetooth');
          break;
        case ConnectivityResult.vpn:
          labels.add('VPN');
          break;
        case ConnectivityResult.other:
          labels.add('Other');
          break;
        case ConnectivityResult.none:
          break;
      }
    }

    if (labels.isEmpty) return 'Offline';
    return labels.join(', ');
  }

  String _truncateText(String value, int maxLength) {
    final trimmed = value.trim();
    if (trimmed.length <= maxLength) return trimmed;
    return trimmed.substring(0, maxLength);
  }

  String? _truncateOptionalText(String value, int maxLength) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length <= maxLength) return trimmed;
    return trimmed.substring(0, maxLength);
  }

  String? _safePhotoUrl(String? url) {
    final trimmed = (url ?? '').trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('javascript:') ||
        lower.startsWith('data:') ||
        trimmed.contains('<') ||
        trimmed.contains('>')) {
      return null;
    }
    if (!(trimmed.startsWith('https://') ||
        trimmed.startsWith('counterfeit/'))) {
      return null;
    }
    return _truncateText(trimmed, 500);
  }

  String _allowedInstrumentType(String value) {
    final trimmed = value.trim().toLowerCase();
    if (trimmed == 'coin') return 'coin';
    return 'note';
  }
}
