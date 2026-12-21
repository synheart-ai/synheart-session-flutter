import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synheart_session/synheart_session.dart';

/// A channel whose watch start fails (or succeeds) the way the plugin would.
class _StartChannel extends SessionChannel {
  _StartChannel(this._start);

  final Future<void> Function() _start;
  final _events = StreamController<SessionEvent>.broadcast();

  @override
  Stream<SessionEvent> get events => _events.stream;

  @override
  Future<void> startSession(SessionConfig config) => _start();

  @override
  Future<void> stopSession(String sessionId) async {}

  void close() => _events.close();
}

/// Runs a short live session over [channel] and returns its events and errors.
Future<({List<SessionEvent> events, List<Object> errors})> _run(
  _StartChannel channel,
) async {
  final session = SynheartSession(
    biosignalProvider: WatchBiosignalProvider(channel: channel),
  );
  final events = <SessionEvent>[];
  final errors = <Object>[];
  final done = Completer<void>();
  session
      .startSession(
        SessionConfig(
          sessionId: 'watch-start',
          mode: SessionMode.typing,
          durationSec: 1,
          profile: const ComputeProfile(windowSec: 10, emitIntervalSec: 1),
        ),
      )
      .listen(events.add, onError: errors.add, onDone: done.complete);
  await done.future.timeout(const Duration(seconds: 10));
  session.dispose();
  channel.close();
  return (events: events, errors: errors);
}

void main() {
  test('a watch that refuses the mode reaches the caller as an error, '
      'and the local session still ends with a summary', () async {
    final result = await _run(
      _StartChannel(
        () => Future.error(
          PlatformException(
            code: 'invalid_state',
            message: 'Missing or invalid mode',
          ),
        ),
      ),
    );

    expect(result.errors, hasLength(1));
    expect(result.errors.single, isA<SessionInvalidStateError>());
    expect(
      (result.errors.single as SessionInvalidStateError).message,
      contains('Missing or invalid mode'),
    );
    expect(result.events.last, isA<SessionSummary>());
  });

  test('a platform with no native plugin is not an error', () async {
    final result = await _run(
      _StartChannel(() => Future.error(MissingPluginException())),
    );

    expect(result.errors, isEmpty);
    expect(result.events.last, isA<SessionSummary>());
  });

  test('a watch that starts reports no error', () async {
    final result = await _run(_StartChannel(() async {}));

    expect(result.errors, isEmpty);
    expect(result.events.last, isA<SessionSummary>());
  });

  test('other native codes map to their error types', () async {
    final denied = await _run(
      _StartChannel(
        () => Future.error(PlatformException(code: 'permission_denied')),
      ),
    );
    expect(denied.errors.single, isA<SessionPermissionDeniedError>());

    final sensor = await _run(
      _StartChannel(
        () => Future.error(PlatformException(code: 'sensor_unavailable')),
      ),
    );
    expect(sensor.errors.single, isA<SessionSensorUnavailableError>());
  });
}
