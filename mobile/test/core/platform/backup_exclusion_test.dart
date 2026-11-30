import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/core/platform/backup_exclusion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(BackupExclusion.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  tearDown(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('iOS calls the platform channel with the path', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    final applied = await BackupExclusion(platform: TargetPlatform.iOS)
        .exclude('/data/quisby/database');
    expect(applied, isTrue);
    expect(calls.single.method, 'excludeFromBackup');
    expect(calls.single.arguments, {'path': '/data/quisby/database'});
  });

  test(
    'Android relies on static backup rules and does not call the channel',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      expect(
        await BackupExclusion(platform: TargetPlatform.android).exclude('/x'),
        isFalse,
      );
      expect(calls, isEmpty);
    },
  );

  test('platform errors are reported as not applied', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'backup_exclusion_failed');
    });
    expect(
      await BackupExclusion(platform: TargetPlatform.iOS).exclude('/x'),
      isFalse,
    );
  });

  test('missing plugin is reported as not applied', () async {
    expect(
      await BackupExclusion(platform: TargetPlatform.iOS).exclude('/x'),
      isFalse,
    );
  });
}
