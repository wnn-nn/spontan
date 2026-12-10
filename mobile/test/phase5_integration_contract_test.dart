import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/constants/api_constants.dart';
import 'package:spontan/core/services/auth_storage.dart';
import 'package:spontan/core/services/event_cache_scope.dart';
import 'package:spontan/core/services/session_data.dart';
import 'package:spontan/models/sponsor_tersimpan_model.dart';
import 'package:spontan/repositories/sponsor_repository.dart';
import 'package:spontan/services/proposal_document_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SessionData.signOut();
    EventCacheScope.reset();
    await ApiConstants.setBaseUrl('http://127.0.0.1:5059/api');
    await AuthStorage.saveToken('synthetic-a');
  });
  tearDown(() async {
    SponsorRepository.instance.remoteBookmarkFetcher = null;
    await SessionData.signOut();
  });
  final managed = Uri.parse(
    'http://127.0.0.1:5059/api/proposal-documents/qa.pdf',
  );

  test('T5.2 managed PDF sends token and disables redirects', () async {
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer synthetic-a');
      expect(request.followRedirects, false);
      return http.Response('%PDF-test', 200);
    });
    expect(
      await ProposalDocumentService.download(managed, client: client),
      isNotEmpty,
    );
  });
  test(
    'T5.2 external host, other port and unrelated paths never receive JWT',
    () async {
      final client = MockClient((request) async {
        expect(request.headers.containsKey('Authorization'), false);
        return http.Response('%PDF-test', 200);
      });
      for (final uri in [
        'https://example.invalid/api/proposal-documents/qa.pdf',
        'http://127.0.0.1:5060/api/proposal-documents/qa.pdf',
        'http://127.0.0.1:5059/external/qa.pdf',
      ]) {
        await ProposalDocumentService.download(Uri.parse(uri), client: client);
      }
    },
  );
  test(
    'T5.2 late PDF response cannot be displayed after switching accounts',
    () async {
      final gate = Completer<http.Response>();
      final entered = Completer<void>();
      final result = ProposalDocumentService.download(
        managed,
        client: MockClient((_) {
          entered.complete();
          return gate.future;
        }),
      );
      await entered.future;
      await AuthStorage.saveToken('synthetic-b');
      final expectation = expectLater(result, throwsException);
      gate.complete(http.Response('%PDF-owner-a', 200));
      await expectation;
    },
  );
  test('T5.2 managed PDF 401 reports expired session', () async {
    await expectLater(
      ProposalDocumentService.download(
        managed,
        client: MockClient((_) async => http.Response('', 401)),
      ),
      throwsException,
    );
    expect(AuthStorage.expiredSession.value, 'synthetic-a');
  });
  test(
    'T5.3 bookmark stub drops foreign owner and missing event rows',
    () async {
      final sponsors = SponsorRepository.instance;
      sponsors.setActiveUser('1');
      EventCacheScope.snapshot({'7'});
      sponsors.remoteBookmarkFetcher = (_) async => [
        SponsorTersimpanModel(
          id: 'valid',
          idUser: '1',
          idEvent: '7',
          idSponsor: 'SPON-001',
          catatan: 'Owner A note',
          createdAt: DateTime(2026),
        ),
        SponsorTersimpanModel(
          id: 'foreign',
          idUser: '2',
          idEvent: '7',
          idSponsor: 'SPON-002',
          catatan: 'Owner B private note',
          createdAt: DateTime(2026),
        ),
        SponsorTersimpanModel(
          id: 'missing',
          idUser: '1',
          idEvent: '8',
          idSponsor: 'SPON-003',
          createdAt: DateTime(2026),
        ),
      ];
      await sponsors.refreshSavedSponsors();
      expect(sponsors.currentSavedCount, 1);
      expect(
        (await sponsors.getSavedBookmark('7', 'SPON-001'))?.catatan,
        'Owner A note',
      );
      expect(await sponsors.isSponsorSaved('7', 'SPON-002'), false);
      sponsors.setActiveUser('2');
      expect(sponsors.currentSavedCount, 0);
    },
  );
}
