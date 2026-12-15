import 'dart:async';
import 'dart:io';

import 'package:dart_code_editor/services/relay_warm_up.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a wake asks the relay and does not wait for the answer', () {
    final pending = Completer<void>();
    final asked = <Uri>[];
    final warm = RelayWarmUp(
      send: (url) {
        asked.add(url);
        return pending.future;
      },
    );

    warm.wake('https://relay.example.com');

    // The request went out, and the line after it runs while the relay has
    // still not answered: nothing here is waiting on the network.
    expect(asked.map((url) => url.toString()), ['https://relay.example.com/health']);
    expect(pending.isCompleted, isFalse);
    expect(warm.asked('https://relay.example.com'), isTrue);
  });

  test('the same address is asked for once', () {
    final asked = <Uri>[];
    final warm = RelayWarmUp(send: (url) async => asked.add(url));

    warm.wake('https://relay.example.com');
    warm.wake('https://relay.example.com');
    warm.wake('https://relay.example.com/');

    expect(asked, hasLength(1));
  });

  test('another address is asked for as well', () {
    final asked = <Uri>[];
    final warm = RelayWarmUp(send: (url) async => asked.add(url));

    warm.wake('https://one.example.com');
    warm.wake('https://two.example.com');

    expect(asked, hasLength(2));
  });

  test('an empty address asks nothing', () {
    final asked = <Uri>[];
    final warm = RelayWarmUp(send: (url) async => asked.add(url));

    warm.wake('');
    warm.wake('   ');

    expect(asked, isEmpty);
    expect(warm.asked(''), isFalse);
  });

  test('a relay that cannot be reached changes nothing', () async {
    final warm = RelayWarmUp(
      send: (url) async => throw const SocketException('no route to host'),
    );

    warm.wake('https://relay.example.com');
    await pumpEventQueue();

    // It was asked, it failed, and nothing was thrown at the caller.
    expect(warm.asked('https://relay.example.com'), isTrue);
  });

  test('a relay that never answers is given up on, quietly', () async {
    final pending = Completer<void>();
    final warm = RelayWarmUp(
      send: (url) => pending.future,
      timeout: const Duration(milliseconds: 10),
    );

    warm.wake('https://relay.example.com');
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(warm.asked('https://relay.example.com'), isTrue);
  });
}
