import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/database/app_database.dart';
import 'package:quisby_rhinestone/data/payload_codec.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/test_storage.dart';

const Map<String, Object?> report = {
  'analysisId': 'a1',
  'status': 'completed',
  'inputUrl': 'https://short.test/x',
  'finalUrl': 'https://final.test/',
  'riskScore': 70,
  'riskLevel': 'high',
  'confidence': 'high',
  'summary': 'Strong warning signs.',
  'expiresAt': '2026-11-30T12:30:00Z',
  'indicators': [
    {
      'code': 'credential_form',
      'category': 'page_behavior',
      'severity': 'high',
      'confidence': 'medium',
      'message': 'Asks for a password.',
    },
    {
      'code': 'redirect_chain',
      'category': 'destination',
      'severity': 'low',
      'confidence': 'high',
      'message': 'Redirects once.',
    },
  ],
  'redirects': [
    {'sequence': 0, 'url': 'https://short.test/x', 'statusCode': 301},
    {'sequence': 1, 'url': 'https://final.test/', 'statusCode': 200},
  ],
};

void main() {
  late TestStorage t;

  setUp(() async => t = await TestStorage.create());
  tearDown(() => t.dispose());

  Future<int> count(String table) async => Sqflite.firstIntValue(await t.db.rawQuery('SELECT COUNT(*) FROM $table'))!;

  group('schema', () {
    test('foreign keys and incremental auto-vacuum are enabled', () async {
      expect((await t.db.rawQuery('PRAGMA foreign_keys')).first.values.first, 1);
      expect((await t.db.rawQuery('PRAGMA auto_vacuum')).first.values.first, 2);
      expect(await t.db.getVersion(), AppDatabase.version);
    });

    test('all tables and required indexes exist', () async {
      final tables = (await t.db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")).map((r) => r['name']);
      expect(
        tables,
        containsAll([
          'scan_entries',
          'analysis_report_copies',
          'analysis_indicators',
          'redirect_hops',
          'local_artifacts',
          'scan_process_events',
          'export_jobs',
        ]),
      );
      final indexes = (await t.db.rawQuery("SELECT name FROM sqlite_master WHERE type='index'")).map((r) => r['name']);
      expect(
        indexes,
        containsAll([
          'idx_scan_entries_scanned_at',
          'idx_scan_entries_payload_type',
          'idx_scan_entries_verdict',
          'idx_scan_entries_payload_hash',
          'idx_report_copies_scan_entry',
          'idx_indicators_report_copy',
          'idx_redirect_hops_report_copy',
          'idx_artifacts_scan_entry',
          'idx_artifacts_report_copy',
          'idx_process_events_scan_entry',
        ]),
      );
    });

    test('migrations run in order on upgrade', () async {
      final path = p.join(t.sandbox.path, 'upgrade.db');
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            for (final statement in AppDatabase.migrations.first) {
              await db.execute(statement);
            }
          },
        ),
      );
      await old.close();
      final reopened = await AppDatabase.open(path, factory: databaseFactoryFfi);
      expect(await reopened.getVersion(), AppDatabase.version);
      await reopened.close();
    });
  });

  group('saving scans', () {
    test('stores entry, classification, heuristics, events, and snapshot', () async {
      final snapshot = await pngBytes(width: 40, height: 30);
      const url = 'http://93.184.216.34/login?view=summary';
      final id = await t.repository.saveScan(t.scan(url, snapshot: snapshot));
      final row = (await t.db.query('scan_entries')).single;
      expect(row['scanned_at'], t.clock.now.millisecondsSinceEpoch);
      expect(row['payload_type'], 'url');
      expect(row['payload_preview'], url);
      expect(row['payload_full'], url);
      expect(row['payload_sensitive'], 0);
      expect(row['local_severity'], 'danger');
      expect(jsonDecode(row['classification_json']! as String), containsPair('host', '93.184.216.34'));
      expect((jsonDecode(row['local_heuristics_json']! as String) as List).length, greaterThanOrEqualTo(2));
      final events = await t.db.query('scan_process_events', orderBy: 'id');
      expect(events.map((e) => e['stage']), ['detected', 'decoded', 'classified', 'heuristics']);
      final artifact = (await t.db.query('local_artifacts')).single;
      expect(
        (artifact['artifact_type'], artifact['width'], artifact['height'], artifact['byte_size']),
        ('qrSnapshot', 40, 30, snapshot.length),
      );
      expect(artifact['sha256'], hasLength(64));
      expect(t.artifacts.fileFor(artifact['relative_path']! as String).existsSync(), isTrue);
      expect((await t.repository.detail(id))!.entry.snapshotPath, artifact['relative_path']);
    });

    test('Wi-Fi passwords are never written to the database', () async {
      await t.repository.saveScan(t.scan('WIFI:T:WPA;S:Cafe;P:hunter2-secret;;', snapshot: await pngBytes()));
      final dump = (await t.db.query('scan_entries')).toString() + (await t.db.query('scan_process_events')).toString();
      expect(dump, isNot(contains('hunter2-secret')));
      final row = (await t.db.query('scan_entries')).single;
      expect(row['payload_full'], isNull);
      expect(row['payload_preview'], 'Wi-Fi: Cafe');
      expect(
        row['payload_hash'],
        PayloadCodec.encode(PayloadClassifier.classify('WIFI:T:WPA;S:Cafe;P:another-fixture;;')).hash,
      );
      expect(t.artifacts.filesOnDisk(), isEmpty);
    });

    test('omits full sensitive payloads and QR artifacts while retaining useful previews', () async {
      const fixtures = [
        (
          'https://example.test/reset/fixture-path?access_token=fixture-query#password=fixture-fragment',
          'example.test',
        ),
        ('otpauth://totp/Demo?secret=fixture-otp', 'Authenticator setup code hidden.'),
        ('otpauth-migration://offline?data=fixture-migration', 'Authenticator setup code hidden.'),
        ('See https://example.test/?token=fixture-embedded', 'See https://example.test/'),
        (
          'mailto:demo@example.test?body=https%3A%2F%2Fexample.test%2F%3Ftoken%3Dfixture-draft',
          'Sensitive content hidden.',
        ),
      ];
      final snapshot = await pngBytes();
      for (final (raw, preview) in fixtures) {
        final id = await t.repository.saveScan(t.scan(raw, snapshot: snapshot));
        final row = (await t.db.query('scan_entries', where: 'id = ?', whereArgs: [id])).single;
        expect(row.toString(), isNot(contains('fixture-')));
        expect(row['payload_full'], isNull);
        expect(row['payload_sensitive'], 1);
        expect(row['payload_preview'], contains(preview));
        expect((await t.repository.detail(id))!.entry.snapshotPath, isNull);
      }
      expect(await count('local_artifacts'), 0);
      expect(t.artifacts.filesOnDisk(), isEmpty);
    });

    test('oversized payloads are capped', () async {
      await t.repository.saveScan(t.scan('otpauth://totp/Demo?secret=fixture-oversized${'x' * 5000}'));
      final row = (await t.db.query('scan_entries')).single;
      expect(row['payload_full'], isNull);
      expect((row['payload_preview']! as String).length, lessThanOrEqualTo(PayloadCodec.maxPreviewLength + 1));
      expect(row.toString(), isNot(contains('fixture-oversized')));
      expect(row['payload_size'], greaterThan(5000));
    });

    test('control characters are neutralized in previews', () {
      expect(PayloadCodec.encode(PayloadClassifier.classify('a\u0007b')).preview, 'a�b');
    });

    test('a failed insert removes the already-written snapshot file', () async {
      await t.db.execute('DROP TABLE scan_process_events');
      await expectLater(t.repository.saveScan(t.scan('hello', snapshot: await pngBytes())), throwsA(anything));
      expect(t.artifacts.filesOnDisk(), isEmpty);
    });
  });

  group('report copies', () {
    test('stores report, indicators, hops, screenshot, verdict, and event', () async {
      final id = await t.repository.saveScan(t.scan('https://short.test/x'));
      await t.repository.saveReportCopy(id, report, screenshot: await pngBytes(), screenshotMimeType: 'image/png');
      expect(await count('analysis_report_copies'), 1);
      expect((await t.db.query('analysis_indicators', orderBy: 'position')).map((r) => r['code']), [
        'credential_form',
        'redirect_chain',
      ]);
      expect((await t.db.query('redirect_hops', orderBy: 'sequence')).map((r) => r['status_code']), [301, 200]);
      final detail = (await t.repository.detail(id))!;
      expect(detail.entry.verdict, RiskLevel.high);
      expect(detail.reportCopy!.report['summary'], 'Strong warning signs.');
      expect(detail.reportCopy!.capturedAt, t.clock.now);
      expect(detail.reportCopy!.screenshotPath, isNotNull);
      expect(detail.events.last.stage, ProcessStage.reportSaved);
      final copy = (await t.db.query('analysis_report_copies')).single;
      expect(copy['backend_expires_at'], DateTime.utc(2026, 11, 30, 12, 30).millisecondsSinceEpoch);
    });

    test('redacts reports, derived rows and new process events before storing them', () async {
      final id = await t.repository.saveScan(t.scan('https://short.test/x'));
      const sensitiveUrl = 'https://short.test/?token=fixture-report';
      const redirect = 'https://final.test/#reset-password/fixture-hop';
      final credentialReport = {
        ...report,
        'inputUrl': sensitiveUrl,
        'finalUrl': redirect,
        'canonicalUrlHash': 'fixture-raw-url-digest',
        'summary': 'Page displayed fixture-report.',
        'page': {'visibleTextSummary': 'Page displayed fixture-hop.'},
        'screenshotUrl': 'https://example.test/artifact',
        'redirects': [
          {'sequence': 0, 'url': redirect, 'statusCode': 301},
        ],
        'indicators': [
          {
            'code': 'redirect_chain',
            'message': 'Evidence contains fixture-hop.',
            'evidence': {'note': 'Echoed fixture-nested.'},
          },
        ],
        'threatIntel': {
          'matches': [
            {'reference': sensitiveUrl, 'authorization': 'fixture-direct', 'note': 'Echoed fixture-nested.'},
          ],
        },
      };
      await t.repository.saveReportCopy(id, credentialReport, screenshot: await pngBytes());
      await t.repository.recordEvent(
        id,
        ProcessStage.quickCheckCompleted,
        detail: {'outcome': 'failed', 'error': sensitiveUrl, 'detail': 'Echoed fixture-event.'},
      );

      for (final table in ['analysis_report_copies', 'analysis_indicators', 'redirect_hops', 'scan_process_events']) {
        expect((await t.db.query(table)).toString(), isNot(contains('fixture-')), reason: table);
      }
      final detail = (await t.repository.detail(id))!;
      expect(detail.reportCopy!.report['riskLevel'], 'high');
      expect(detail.reportCopy!.report['inputUrl'], 'https://short.test');
      expect(detail.reportCopy!.report['finalUrl'], 'https://final.test');
      expect(detail.reportCopy!.report['redirects'], hasLength(1));
      expect(detail.reportCopy!.screenshotPath, isNull);
      expect(detail.events.last.detail?['outcome'], 'failed');
      expect(detail.events.last.detail, {'outcome': 'failed'});
      expect(detail.entry.quickCheckFailed, isTrue);
      expect(t.artifacts.filesOnDisk(), isEmpty);
      expect(credentialReport['inputUrl'], sensitiveUrl);
    });

    test('a sensitive owning scan keeps report images and prose out of storage', () async {
      final id = await t.repository.saveScan(t.scan('https://short.test/x?token=fixture-owning-scan'));
      await t.repository.saveReportCopy(id, {
        ...report,
        'summary': 'Page displayed fixture-owning-scan.',
      }, screenshot: await pngBytes());

      final detail = (await t.repository.detail(id))!;
      expect(detail.reportCopy!.report['summary'], isNull);
      expect(detail.reportCopy!.screenshotPath, isNull);
      expect(t.artifacts.filesOnDisk(), isEmpty);
    });

    test('recordEvent appends to the timeline', () async {
      final id = await t.repository.saveScan(t.scan('https://a.test'));
      await t.repository.recordEvent(id, ProcessStage.remoteRequested, detail: {'analysisId': 'x'});
      final detail = (await t.repository.detail(id))!;
      expect(detail.events.last.stage, ProcessStage.remoteRequested);
      expect(detail.events.last.detail, {'analysisId': 'x'});
    });
  });

  group('listing', () {
    test('reads the latest completed Quick Check from stored events after reopening', () async {
      final failed = await t.repository.saveScan(t.scan('https://failed.test/'));
      final retried = await t.repository.saveScan(t.scan('https://retried.test/'));
      final unfinished = await t.repository.saveScan(t.scan('https://unfinished.test/'));
      final legacy = await t.repository.saveScan(t.scan('https://legacy.test/'));
      await t.repository.recordEvent(failed, ProcessStage.quickCheckCompleted, detail: {'outcome': 'offline'});
      await t.repository.recordEvent(failed, ProcessStage.quickCheckRequested);
      await t.repository.recordEvent(retried, ProcessStage.quickCheckCompleted, detail: {'outcome': 'timeout'});
      await t.repository.recordEvent(retried, ProcessStage.quickCheckCompleted, detail: {'outcome': 'completed'});
      await t.repository.recordEvent(unfinished, ProcessStage.quickCheckRequested);
      await t.db.insert('scan_process_events', {
        'scan_entry_id': legacy,
        'stage': ProcessStage.quickCheckCompleted.name,
        'occurred_at': t.clock.now.millisecondsSinceEpoch,
        'detail_json': '{invalid legacy JSON',
      });

      final reopened = await databaseFactoryFfi.openDatabase(
        t.db.path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(reopened.close);
      final entries = await ScanRepository(reopened, t.artifacts).list();
      expect(entries.where((entry) => entry.quickCheckFailed).map((entry) => entry.id), [failed]);
      expect(entries.every((entry) => entry.verdict == null), isTrue);
    });

    Future<void> seed() async {
      for (var i = 0; i < 5; i++) {
        await t.repository.saveScan(t.scan('https://site$i.test/', at: t.clock.now.subtract(Duration(days: i))));
      }
      await t.repository.saveScan(t.scan('WIFI:S:Home;T:nopass;;', at: t.clock.now.subtract(const Duration(hours: 1))));
      final textId = await t.repository.saveScan(
        t.scan('100% off_today', at: t.clock.now.subtract(const Duration(days: 40))),
      );
      await t.repository.saveReportCopy(textId, {...report, 'riskLevel': 'suspicious'});
    }

    test('newest first with pagination', () async {
      await seed();
      final first = await t.repository.list(limit: 3);
      final second = await t.repository.list(limit: 3, offset: 3);
      expect(first.map((e) => e.preview), ['https://site0.test/', 'Wi-Fi: Home', 'https://site1.test/']);
      expect(second.length, 3);
      expect(await t.repository.count(), 7);
    });

    test('filters by type, verdict, date, and search (with LIKE wildcards escaped)', () async {
      await seed();
      expect(
        (await t.repository.list(filter: const HistoryFilter(types: {PayloadType.wifi}))).single.preview,
        'Wi-Fi: Home',
      );
      expect(
        (await t.repository.list(filter: const HistoryFilter(verdicts: {RiskLevel.suspicious}))).single.preview,
        '100% off_today',
      );
      expect(
        (await t.repository.list(filter: HistoryFilter(since: t.clock.now.subtract(const Duration(days: 2))))).length,
        4,
      );
      expect(
        (await t.repository.list(filter: const HistoryFilter(search: 'site3'))).single.preview,
        'https://site3.test/',
      );
      expect((await t.repository.list(filter: const HistoryFilter(search: '%'))).single.preview, '100% off_today');
      expect((await t.repository.list(filter: const HistoryFilter(search: '_today'))).length, 1);
      expect(await t.repository.list(filter: const HistoryFilter(search: 'nothing-matches')), isEmpty);
    });

    test('null-verdict filtering: IS NULL alone, combined, and exclusion by IN', () async {
      await seed();
      // seed(): only '100% off_today' has a verdict (suspicious); the other 6 have NULL
      expect((await t.repository.list(filter: const HistoryFilter(includeNullVerdict: true))).length, 6);
      expect(
        (await t.repository.list(
          filter: const HistoryFilter(verdicts: {RiskLevel.suspicious}, includeNullVerdict: true),
        )).length,
        7,
      );
      expect(
        (await t.repository.list(filter: const HistoryFilter(verdicts: {RiskLevel.high}, includeNullVerdict: true)))
            .length,
        6,
      );
      // without the flag, IN never matches NULL rows
      expect(await t.repository.list(filter: const HistoryFilter(verdicts: {RiskLevel.high})), isEmpty);
    });
  });

  group('deleting one entry', () {
    test('removes rows across all tables and the files', () async {
      final id = await t.repository.saveScan(t.scan('https://short.test/x', snapshot: await pngBytes()));
      await t.repository.saveReportCopy(id, report, screenshot: await pngBytes());
      final keep = await t.repository.saveScan(t.scan('keep me', snapshot: await pngBytes()));
      expect(t.artifacts.filesOnDisk(), hasLength(3));
      await t.repository.delete(id);
      for (final table in ['analysis_report_copies', 'analysis_indicators', 'redirect_hops', 'scan_process_events']) {
        final remaining = await t.db.rawQuery(
          table == 'scan_process_events'
              ? 'SELECT COUNT(*) FROM $table WHERE scan_entry_id = ?'
              : 'SELECT COUNT(*) FROM $table',
          table == 'scan_process_events' ? [id] : null,
        );
        expect(Sqflite.firstIntValue(remaining), 0, reason: table);
      }
      expect(t.artifacts.filesOnDisk(), hasLength(1));
      expect(await t.repository.detail(id), isNull);
      expect(await t.repository.detail(keep), isNotNull);
    });
  });
}
