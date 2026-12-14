import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/startup_network_gate.dart';
import 'package:plezy/utils/app_logger.dart';
import 'package:plezy/utils/endpoint_race.dart';

typedef _Result = ({String url, bool ok});

void main() {
  setUp(() {
    StartupNetworkGate.instance.resetForTest();
    MemoryLogOutput.clearLogs();
    setLoggerLevel(true);
  });
  tearDown(() {
    StartupNetworkGate.instance.resetForTest();
    MemoryLogOutput.clearLogs();
  });

  Stream<EndpointRaceSelection<String, _Result>> race({
    required List<String> candidates,
    required Future<_Result> Function(String url) probe,
    required Future<_Result> Function(String url) measure,
    void Function()? onFirstDecided,
    bool Function(String candidate, String first)? shouldMeasure,
    int measureConcurrency = defaultEndpointMeasureConcurrency,
  }) {
    return raceEndpointCandidates<String, _Result>(
      label: 'test',
      candidates: candidates,
      urlOf: (c) => c,
      probe: (c, _) => probe(c),
      measure: measure,
      isSuccess: (r) => r.ok,
      selectBestCandidate: (results) => results.keys.first,
      onFirstDecided: onFirstDecided,
      beforeSweep: StartupNetworkGate.instance.whenOpen,
      shouldMeasure: shouldMeasure,
      measureConcurrency: measureConcurrency,
      preferredTimeout: const Duration(milliseconds: 500),
      preferredHeadStart: const Duration(milliseconds: 60),
      raceTimeout: const Duration(milliseconds: 500),
    );
  }

  group('selectEndpointsToMeasure', () {
    test('always measures the winner first and each URL once', () {
      expect(selectEndpointsToMeasure(['a', 'b', 'a', 'c'], first: 'c', urlOf: (c) => c), ['c', 'a', 'b']);
    });

    test('drops candidates the filter rejects but keeps the winner', () {
      expect(
        selectEndpointsToMeasure(['a', 'b', 'c'], first: 'b', urlOf: (c) => c, shouldMeasure: (c, _) => c == 'a'),
        ['b', 'a'],
      );
    });
  });

  test('runWithConcurrencyLimit never exceeds the limit and runs every item', () async {
    var inFlight = 0;
    var peak = 0;
    final done = <int>[];
    await runWithConcurrencyLimit<int>(List.generate(10, (i) => i), 3, (i) async {
      inFlight++;
      if (inFlight > peak) peak = inFlight;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      inFlight--;
      done.add(i);
    });
    expect(peak, 3);
    expect(done..sort(), List.generate(10, (i) => i));
  });

  test('without beforeSweep the sweep never waits (Jellyfin awaits the whole race to connect)', () async {
    StartupNetworkGate.instance.arm();
    final selections = await raceEndpointCandidates<String, _Result>(
      label: 'test',
      candidates: const ['a'],
      urlOf: (c) => c,
      probe: (c, _) async => (url: c, ok: true),
      measure: (c) async => (url: c, ok: true),
      isSuccess: (r) => r.ok,
      selectBestCandidate: (results) => results.keys.first,
    ).toList().timeout(const Duration(seconds: 2));
    expect(selections.map((s) => s.phase), [EndpointRacePhase.first, EndpointRacePhase.best]);
  });

  test('phase 1 winner is emitted while the sweep waits for the startup gate', () {
    fakeAsync((async) {
      StartupNetworkGate.instance.arm();
      final measured = <String>[];
      final selections = <EndpointRaceSelection<String, _Result>>[];
      race(
        candidates: ['a', 'b'],
        probe: (url) async => (url: url, ok: url == 'a'),
        measure: (url) async {
          measured.add(url);
          return (url: url, ok: true);
        },
      ).listen(selections.add);

      async.elapse(const Duration(seconds: 5));
      expect(selections.map((s) => s.phase), [EndpointRacePhase.first]);
      expect(measured, isEmpty, reason: 'no sweep probes while Home loads');

      StartupNetworkGate.instance.open('home_first_load');
      async.elapse(const Duration(milliseconds: 10));
      expect(measured, unorderedEquals(['a', 'b']));
      expect(selections.map((s) => s.phase), [EndpointRacePhase.first, EndpointRacePhase.best]);
    });
  });

  test('onFirstDecided fires once a winner exists and losing failures are not logged', () {
    fakeAsync((async) {
      var decided = 0;
      final loser = Completer<_Result>();
      race(
        candidates: ['winner', 'loser'],
        probe: (url) => url == 'winner' ? Future.value((url: url, ok: true)) : loser.future,
        measure: (url) async => (url: url, ok: false),
        onFirstDecided: () {
          decided++;
          // The caller aborts the losers here; model the aborted probe.
          if (!loser.isCompleted) loser.complete((url: 'loser', ok: false));
        },
      ).listen((_) {});
      async.elapse(const Duration(milliseconds: 10));

      expect(decided, 1);
      final failureLogs = MemoryLogOutput.getLogs().where((e) => e.message.contains('endpoint candidate failed'));
      expect(failureLogs, isEmpty);
    });
  });

  test('sweep measures only accepted candidates with bounded concurrency', () {
    fakeAsync((async) {
      var inFlight = 0;
      var peak = 0;
      final measured = <String>[];
      final candidates = ['w', for (var i = 0; i < 12; i++) 'local$i', for (var i = 0; i < 6; i++) 'relay$i'];
      race(
        candidates: candidates,
        probe: (url) async => (url: url, ok: url == 'w'),
        measureConcurrency: 4,
        shouldMeasure: (candidate, _) => !candidate.startsWith('relay'),
        measure: (url) async {
          measured.add(url);
          inFlight++;
          if (inFlight > peak) peak = inFlight;
          await Future<void>.delayed(const Duration(milliseconds: 100));
          inFlight--;
          return (url: url, ok: true);
        },
      ).listen((_) {});
      async.elapse(const Duration(seconds: 5));

      expect(peak, 4);
      expect(measured.length, 13);
      expect(measured.where((u) => u.startsWith('relay')), isEmpty);
    });
  });
}
