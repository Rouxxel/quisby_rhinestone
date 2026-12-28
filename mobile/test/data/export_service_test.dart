import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/data/export/csv_codec.dart';
import 'package:quisby_rhinestone/data/export/export_service.dart';

import '../helpers/test_storage.dart';
import 'scan_repository_test.dart' show report;

void main() {
  late TestStorage t;
  late ExportService service;

  setUp(() async {
    t = await TestStorage.create();
    service = ExportService(t.db, t.artifacts, t.directories, clock: t.clock.call);
  });
  tearDown(() => t.dispose());

  Archive unzip(File file) => ZipDecoder().decodeBytes(file.readAsBytesSync());

  String csv(Archive archive, String name) =>
      utf8.decode(archive.files.firstWhere((f) => f.name == name).content as List<int>);

  group('CsvCodec', () {
    test('quotes fields containing commas, quotes, and line breaks; doubles quotes', () {
      expect(CsvCodec.field('a,b'), '"a,b"');
      expect(CsvCodec.field('say "hi"'), '"say ""hi"""');
      expect(CsvCodec.field('two\nlines'), '"two\nlines"');
      expect(CsvCodec.field('plain'), 'plain');
      expect(CsvCodec.field(null), '');
    });

    test('escapes spreadsheet formula injection prefixes', () {
      for (final prefix in ['=', '+', '-', '@', '\t']) {
        expect(CsvCodec.field('${prefix}cmd'), "'${prefix}cmd");
      }
      // A carriage return forces RFC 4180 quoting; the apostrophe stays the first character inside.
      expect(CsvCodec.field('\rcmd'), "\"'\rcmd\"");
      expect(CsvCodec.field(-5), "'-5");
      expect(CsvCodec.field('safe'), 'safe');
    });

    test('records end with CRLF per RFC 4180', () {
      final text = CsvCodec.encode([
        ['a', 'b'],
        ['1', '2'],
      ]);
      expect(text, 'a,b\r\n1,2\r\n');
    });

    test('timestamps are ISO 8601 UTC', () {
      expect(CsvCodec.iso8601(DateTime.utc(2026, 11, 30, 12, 30).millisecondsSinceEpoch), '2026-11-30T12:30:00.000Z');
    });
  });

  group('ZIP structure', () {
    test('contains manifest and all six CSV tables', () async {
      await t.repository.saveScan(t.scan('https://example.com/'));
      final result = await service.export(const ExportOptions());
      final names = unzip(result.file).files.map((f) => f.name).toSet();
      expect(
        names,
        containsAll([
          'manifest.json',
          'scan_entries.csv',
          'analysis_reports.csv',
          'analysis_indicators.csv',
          'redirect_hops.csv',
          'scan_process_events.csv',
          'artifacts.csv',
        ]),
      );
    });

    test('manifest counts match the exported rows', () async {
      final id = await t.repository.saveScan(t.scan('https://example.com/', snapshot: await pngBytes()));
      await t.repository.saveReportCopy(id, report, screenshot: await pngBytes(), screenshotMimeType: 'image/png');
      final result = await service.export(const ExportOptions(includeSnapshots: true, includeArtifacts: true));
      final archive = unzip(result.file);
      final manifest = jsonDecode(csv(archive, 'manifest.json')) as Map<String, Object?>;
      final counts = manifest['counts']! as Map<String, Object?>;
      expect(counts['scanEntries'], 1);
      expect(counts['analysisReports'], 1);
      expect(counts['analysisIndicators'], 2);
      expect(counts['redirectHops'], 2);
      expect(counts['artifactFiles'], 2);
      expect(manifest['profile'], 'redacted');
      expect(manifest['manifestVersion'], 1);
      expect(archive.files.where((f) => f.name.startsWith('artifacts/')).length, 2);
    });
  });

  group('redaction profiles', () {
    test('redacted export omits raw payloads and classification detail', () async {
      await t.repository.saveScan(t.scan('https://user:pw@example.com/?token=secret123'));
      final archive = unzip((await service.export(const ExportOptions())).file);
      final entries = csv(archive, 'scan_entries.csv');
      expect(entries, isNot(contains('payload_full')));
      expect(entries, isNot(contains('classification_json')));
      expect(entries, isNot(contains('secret123')));
      expect(entries, isNot(contains('user:pw')));
    });

    test('redacted archive omits legacy content and derivatives from every table and manifest', () async {
      const marker = 'fixture-legacy-private-data';
      final id = await t.repository.saveScan(t.scan('https://example.test/', snapshot: await pngBytes()));
      final reportId = await t.repository.saveReportCopy(
        id,
        report,
        screenshot: await pngBytes(),
        screenshotMimeType: 'image/png',
      );
      const privateUrl = 'https://example.test/private/$marker?next=$marker';
      await t.db.update(
        'scan_entries',
        {
          'payload_preview': privateUrl,
          'payload_full': privateUrl,
          'payload_hash': marker,
          'remote_analysis_id': marker,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await t.db.update(
        'analysis_report_copies',
        {
          'input_url': privateUrl,
          'final_url': 'https://$marker:fixture@example.test/path',
          'summary': marker,
          'remote_analysis_id': marker,
          'report_json': jsonEncode({'unknownKey': marker}),
        },
        where: 'id = ?',
        whereArgs: [reportId],
      );
      await t.db.update('analysis_indicators', {'message': marker}, where: 'report_copy_id = ?', whereArgs: [reportId]);
      await t.db.update(
        'analysis_indicators',
        {'code': marker},
        where: 'report_copy_id = ? AND code != ?',
        whereArgs: [reportId, 'credential_form'],
      );
      await t.db.update('redirect_hops', {'url': privateUrl}, where: 'report_copy_id = ?', whereArgs: [reportId]);
      await t.db.update(
        'scan_process_events',
        {
          'detail_json': jsonEncode({'unknown': marker}),
        },
        where: 'scan_entry_id = ?',
        whereArgs: [id],
      );
      final files = await t.db.query('local_artifacts');
      for (final (i, file) in files.indexed) {
        final name = '$marker-$i.png';
        await t.artifacts.fileFor(file['relative_path']! as String).rename(t.artifacts.fileFor(name).path);
        await t.db.update(
          'local_artifacts',
          {'relative_path': name, 'sha256': marker},
          where: 'id = ?',
          whereArgs: [file['id']],
        );
      }
      final textArchive = unzip((await service.export(const ExportOptions())).file);
      expect(textArchive.files, hasLength(7));
      for (final file in textArchive.files) {
        expect(file.name, isNot(contains(marker)));
        expect(utf8.decode(file.content as List<int>), isNot(contains(marker)), reason: file.name);
      }
      expect(csv(textArchive, 'scan_entries.csv'), contains('https://example.test'));
      expect(csv(textArchive, 'analysis_reports.csv'), contains('https://example.test'));
      final indicators = csv(textArchive, 'analysis_indicators.csv');
      expect(indicators, contains(',page_behavior,high,medium,'));
      expect(indicators, isNot(contains('credential_form')));
      expect(csv(textArchive, 'redirect_hops.csv'), contains('https://example.test'));

      final withImages = unzip(
        (await service.export(const ExportOptions(includeSnapshots: true, includeArtifacts: true))).file,
      );
      final imageMembers = withImages.files.where((file) => file.name.startsWith('artifacts/'));
      expect(imageMembers, hasLength(2));
      for (final file in imageMembers) {
        expect(file.name, isNot(contains(marker)));
        expect(csv(withImages, 'artifacts.csv'), contains(file.name.substring('artifacts/'.length)));
      }
      expect(csv(withImages, 'artifacts.csv'), isNot(contains(marker)));
    });

    test('complete export includes retained payloads but cannot recover newly omitted credentials', () async {
      const ordinary = 'https://example.com/?view=menu';
      const legacy = 'https://example.com/?token=fixture-legacy';
      const newCredential = 'fixture-newly-omitted';

      await t.repository.saveScan(t.scan(ordinary));
      final legacyId = await t.repository.saveScan(t.scan(legacy));
      // Emulate an older row with a retained full payload; F-07 never rewrites it.
      await t.db.update('scan_entries', {'payload_full': legacy}, where: 'id = ?', whereArgs: [legacyId]);
      await t.repository.saveScan(t.scan('https://example.com/?token=$newCredential'));

      final archive = unzip((await service.export(const ExportOptions(profile: ExportProfile.complete))).file);
      final entries = csv(archive, 'scan_entries.csv');
      expect(entries, contains('payload_full'));
      expect(entries, contains('classification_json'));
      expect(entries, contains('$ordinary,$ordinary'));
      expect(entries, contains(legacy));
      for (final file in archive.files.where((file) => file.isFile)) {
        expect(utf8.decode(file.content as List<int>), isNot(contains(newCredential)), reason: file.name);
      }
    });

    test('Wi-Fi passwords never appear even in a complete export', () async {
      await t.repository.saveScan(t.scan('WIFI:T:WPA;S:HomeNet;P:hunter2;;'));
      final archive = unzip((await service.export(const ExportOptions(profile: ExportProfile.complete))).file);
      for (final file in archive.files) {
        if (!file.isFile) continue;
        expect(utf8.decode(file.content as List<int>, allowMalformed: true), isNot(contains('hunter2')));
      }
    });
  });

  group('options and records', () {
    test('date range filters entries and their child rows', () async {
      final old = await t.repository.saveScan(
        t.scan('https://old.test/', at: t.clock.now.subtract(const Duration(days: 40))),
      );
      await t.repository.saveReportCopy(old, report);
      await t.repository.saveScan(t.scan('https://new.test/'));
      final result = await service.export(ExportOptions(since: t.clock.now.subtract(const Duration(days: 30))));
      final archive = unzip(result.file);
      expect(result.entryCount, 1);
      expect(csv(archive, 'scan_entries.csv'), contains('new.test'));
      expect(csv(archive, 'scan_entries.csv'), isNot(contains('old.test')));
      expect(csv(archive, 'analysis_reports.csv').split('\r\n'), hasLength(2)); // header + CRLF terminator only
    });

    test('artifact files are only included when requested', () async {
      await t.repository.saveScan(t.scan('https://example.com/', snapshot: await pngBytes()));
      final without = unzip((await service.export(const ExportOptions())).file);
      expect(without.files.where((f) => f.name.startsWith('artifacts/')).length, 0);
      final withSnapshots = unzip((await service.export(const ExportOptions(includeSnapshots: true))).file);
      expect(withSnapshots.files.where((f) => f.name.startsWith('artifacts/')).length, 1);
    });

    test('exports are recorded in export_jobs', () async {
      await t.repository.saveScan(t.scan('https://example.com/'));
      final result = await service.export(const ExportOptions());
      final rows = await t.db.query('export_jobs');
      expect(rows, hasLength(1));
      expect(rows.single['status'], 'completed');
      expect(rows.single['profile'], 'redacted');
      expect(rows.single['byte_size'], result.byteSize);
      expect(rows.single['entry_count'], 1);
      expect(rows.single['file_name'], isNotNull);
      expect(rows.single['completed_at'], isNotNull);
    });

    test('failures are recorded with their error', () async {
      await t.directories.temporary.delete(recursive: true);
      await expectLater(service.export(const ExportOptions()), throwsA(anything));
      final rows = await t.db.query('export_jobs');
      expect(rows.single['status'], 'failed');
      expect(rows.single['error'], isNotNull);
    });
  });
}
