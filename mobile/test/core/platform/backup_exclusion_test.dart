import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/core/platform/backup_exclusion.dart';
import 'package:quisby_rhinestone/core/storage/app_directories.dart';

const _androidMain = 'android/app/src/main';

String _xmlSection(String source, String name) =>
    RegExp('<$name(?:\\s[^>]*)?>([\\s\\S]*?)</$name>').firstMatch(source)!.group(1)!;

String _readXml(String path) =>
    File('$_androidMain/$path').readAsStringSync().replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

void _expectBackupPolicy(String rules) {
  final excludedDomains = <String, String>{
    for (final match in RegExp(r'<exclude\b[^>]*/>').allMatches(rules))
      RegExp(r'\bdomain="([^"]+)"').firstMatch(match[0]!)![1]!: RegExp(r'\bpath="([^"]+)"').firstMatch(match[0]!)![1]!,
  };
  for (final domain in ['root', 'file', 'database', 'external']) {
    expect(excludedDomains[domain], anyOf('.', './'), reason: 'Exclude the entire $domain directory.');
  }
  expect(excludedDomains.keys, isNot(contains('sharedpref')));
  expect(excludedDomains.keys, isNot(contains('device_sharedpref')));
  // An include list would change the default eligibility of shared preferences.
  expect(RegExp(r'<include\b').hasMatch(rules), isFalse);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(BackupExclusion.channelName);
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  tearDown(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('Android manifest enables preference backups and selects both exclusion policies', () {
    final applicationTag = RegExp(r'<application\b[^>]*>').firstMatch(_readXml('AndroidManifest.xml'))![0]!;
    expect(applicationTag, contains('android:allowBackup="true"'));
    expect(applicationTag, contains('android:fullBackupContent="@xml/backup_rules"'));
    expect(applicationTag, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
  });

  test('Android legacy backup rules exclude scan file domains', () {
    _expectBackupPolicy(_xmlSection(_readXml('res/xml/backup_rules.xml'), 'full-backup-content'));
  });

  for (final section in ['cloud-backup', 'device-transfer']) {
    test('Android $section rules exclude scan file domains', () {
      final rules = _xmlSection(_readXml('res/xml/data_extraction_rules.xml'), 'data-extraction-rules');
      _expectBackupPolicy(_xmlSection(rules, section));
    });
  }

  test('iOS native source registers the backup channel and sets the exclusion flag', () {
    final source = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(source, contains('BackupExclusionChannel.register(messenger: registrar.messenger())'));
    expect(source, contains(BackupExclusion.channelName));
    expect(source, contains('call.method == "excludeFromBackup"'));
    expect(source, contains('arguments["path"]'));
    expect(source, contains('values.isExcludedFromBackup = true'));
    expect(source, contains('try url.setResourceValues(values)'));
  });

  test('iOS sends the persistent scan directories to the mocked native bridge', () async {
    final sandbox = await Directory.systemTemp.createTemp('quisby-backup-');
    addTearDown(() => sandbox.delete(recursive: true));
    final support = Directory(p.join(sandbox.path, 'Application Support'));
    final cache = Directory(p.join(sandbox.path, 'Caches'));
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final path = (call.arguments as Map<Object?, Object?>)['path']! as String;
      expect(Directory(path).existsSync(), isTrue);
      return true;
    });

    final directories = await AppDirectories.resolve(
      supportDirectory: () async => support,
      temporaryDirectory: () async => cache,
      backupExclusion: BackupExclusion(platform: TargetPlatform.iOS),
    );

    final root = p.join(support.path, 'quisby_rhinestone');
    expect(directories.database.path, p.join(root, 'database'));
    expect(directories.artifacts.path, p.join(root, 'artifacts'));
    expect(directories.exports.path, p.join(root, 'exports'));
    expect(directories.temporary.path, p.join(cache.path, 'quisby_rhinestone'));
    expect(calls.map((call) => call.method), everyElement('excludeFromBackup'));
    expect(calls.map((call) => call.arguments), [
      {'path': root},
      {'path': directories.database.path},
      {'path': directories.artifacts.path},
      {'path': directories.exports.path},
    ]);
  });

  test('iOS calls the platform channel with the path', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    final applied = await BackupExclusion(platform: TargetPlatform.iOS).exclude('/data/quisby/database');
    expect(applied, isTrue);
    expect(calls.single.method, 'excludeFromBackup');
    expect(calls.single.arguments, {'path': '/data/quisby/database'});
  });

  test('Android relies on static backup rules and does not call the channel', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    expect(await BackupExclusion(platform: TargetPlatform.android).exclude('/x'), isFalse);
    expect(calls, isEmpty);
  });

  test('platform errors are reported as not applied', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'backup_exclusion_failed');
    });
    expect(await BackupExclusion(platform: TargetPlatform.iOS).exclude('/x'), isFalse);
  });

  test('missing plugin is reported as not applied', () async {
    expect(await BackupExclusion(platform: TargetPlatform.iOS).exclude('/x'), isFalse);
  });
}
