import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/data/export/export_service.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';

import 'data/scan_repository_test.dart' show report;
import 'helpers/test_storage.dart';

/// Performance harness for Phase 14. Not a pass/fail test — measures real
/// timings against a real (ffi) SQLite database seeded with thousands of
/// entries and prints them as a `PERFORMANCE=<json>` line for the record in
/// documentation/quality/PERFORMANCE.md.
///
/// Run with: flutter test test/performance_benchmark_test.dart
void main() {
  test('performance benchmark with 2000 entries', () async {
    final t = await TestStorage.create();
    final out = <String, Object?>{};
    final sw = Stopwatch()..start();

    // ---- seeding: 2000 entries, every 10th with a full report copy ----
    String? lastId;
    for (var i = 0; i < 2000; i++) {
      t.clock.now = t.clock.now.add(const Duration(minutes: 1));
      lastId = await t.repository.saveScan(
        t.scan('https://example$i.test/path?q=$i'),
      );
      if (i % 10 == 0) {
        await t.repository.saveReportCopy(lastId, report);
      }
    }
    sw.stop();
    out['seed_2000_entries_ms'] = sw.elapsedMilliseconds;
    out['seed_ms_per_entry'] = sw.elapsedMilliseconds / 2000;

    final dbSize = File(t.db.path).lengthSync();
    out['database_bytes_2000_entries'] = dbSize;

    // ---- history list queries ----
    Future<int> timeList() async {
      final s = Stopwatch()..start();
      final entries = await t.repository.list();
      s.stop();
      expect(entries, isNotEmpty);
      return s.elapsedMilliseconds;
    }

    // warm-up then measure
    await timeList();
    final listTimes = [for (var i = 0; i < 5; i++) await timeList()];
    out['history_list_ms_runs'] = listTimes;
    listTimes.sort();
    out['history_list_ms_median'] = listTimes[listTimes.length ~/ 2];

    // ---- detail lookup ----
    final s2 = Stopwatch()..start();
    final detail = await t.repository.detail(lastId!);
    s2.stop();
    expect(detail, isNotNull);
    out['detail_lookup_ms'] = s2.elapsedMilliseconds;

    // ---- classification throughput (on-device parser) ----
    const samples = [
      'https://example.com/path?a=1&b=2',
      'WIFI:T:WPA;S:mynetwork;P:secret123;;',
      'tel:+15551234567',
      'mailto:someone@example.com?subject=hi',
      'smsto:+15551234567:hello there',
      'geo:52.5200,13.4050?q=berlin',
      'BEGIN:VCARD\nVERSION:3.0\nFN:Test Person\nEND:VCARD',
      'otpauth://totp/Example:user?secret=JBSWY3DPEHPK3PXP',
    ];
    final s3 = Stopwatch()..start();
    for (var round = 0; round < 1000; round++) {
      samples.forEach(PayloadClassifier.classify);
    }
    s3.stop();
    out['classify_ms_per_1000_rounds_8_types'] = s3.elapsedMilliseconds;
    out['classify_us_per_payload'] = s3.elapsedMicroseconds / 8000;

    // ---- export of the full archive ----
    final exporter = ExportService(t.db, t.artifacts, t.directories, clock: t.clock.call);
    final s4 = Stopwatch()..start();
    final result = await exporter.export(const ExportOptions());
    s4.stop();
    out['export_full_archive_ms'] = s4.elapsedMilliseconds;
    out['export_zip_bytes'] = result.byteSize;
    out['export_entry_count'] = result.entryCount;
    expect(result.entryCount, greaterThanOrEqualTo(2000));

    // ---- storage usage calculation over the populated database ----
    final s5 = Stopwatch()..start();
    await t.storage.usage();
    s5.stop();
    out['storage_usage_summary_ms'] = s5.elapsedMilliseconds;

    stdout.writeln('PERFORMANCE=${jsonEncode(out)}');

    await t.dispose();
  }, timeout: const Timeout(Duration(minutes: 10)));
}
