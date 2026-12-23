import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/haptics.dart';
import 'package:salon_mobile/screens/settings_screen.dart';

import 'fakes.dart';

class _BrokenStorage extends Fake implements FlutterSecureStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<String?>.error(PlatformException(code: 'keystore'));
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final vibrations = <Object?>[];

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    haptics.enabled.value = true;
    vibrations.clear();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          vibrations.add(call.arguments);
        }
        return null;
      },
    );
  });

  tearDown(
    () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );

  test('a press vibrates only while the setting is on', () async {
    final setting = Haptics();

    setting.press();
    expect(vibrations, ['HapticFeedbackType.lightImpact']);

    await setting.setEnabled(false);
    setting.press();
    expect(vibrations, hasLength(1));

    await setting.setEnabled(true);
    setting.press();
    expect(vibrations, hasLength(2));
  });

  test('the setting is kept after a restart', () async {
    await Haptics().setEnabled(false);
    final restarted = Haptics();
    await restarted.load();
    expect(restarted.enabled.value, isFalse);

    await restarted.setEnabled(true);
    final again = Haptics();
    await again.load();
    expect(again.enabled.value, isTrue);
  });

  test('a failing storage does not crash and the choice applies', () async {
    final setting = Haptics(storage: _BrokenStorage());

    await setting.load();
    expect(setting.enabled.value, isTrue);

    await setting.setEnabled(false);
    expect(setting.enabled.value, isFalse);
  });

  testWidgets('the switch in Settings turns the vibration off', (tester) async {
    final handle = tester.ensureSemantics();
    final session = DaemonSession(salon, 'saved', httpAdapter: FakeDaemon());
    await tester.pumpWidget(
      themed(SettingsScreen(session: session, onForget: () {})),
    );
    await tester.pumpAndSettle();
    final row = find.byType(SwitchListTile);

    expect(
      tester.getSemantics(row),
      isSemantics(
        label:
            'Vibration\nAndroid can turn off touch vibration for all apps: '
            'if so, the phone does not vibrate.',
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
      ),
    );
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));

    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(row),
      isSemantics(hasToggledState: true, isToggled: false),
    );
    haptics.press();
    expect(vibrations, isEmpty);
    final restarted = Haptics();
    await restarted.load();
    expect(restarted.enabled.value, isFalse);
    handle.dispose();
  });
}
