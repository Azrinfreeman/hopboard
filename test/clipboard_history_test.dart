import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_clipboard/app/controller.dart';
import 'package:local_clipboard/core/identity.dart';
import 'package:local_clipboard/features/history/clipboard_history.dart';
import 'package:local_clipboard/features/history/history_dialog.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('history caps, deduplicates and expires text', () {
    var elapsed = Duration.zero;
    final history = ClipboardHistory(onChange: () {}, now: () => elapsed);
    addTearDown(history.clear);
    for (var number = 0; number < 30; number++) {
      history.record('copy $number');
    }
    expect(history.entries.length, 25);
    expect(history.entries.last.text, 'copy 5');
    final replaced = history.entries.last;
    history.record(replaced.text);
    expect(history.contains(replaced), isFalse);
    expect(history.entries.first.text, 'copy 5');
    expect(history.entries.length, 25);
    history.record('invalid\u0000text');
    expect(history.entries.first.text, 'copy 5');
    elapsed = const Duration(minutes: 5);
    expect(history.entries, isEmpty);
  });

  testWidgets('opted-in history stays local and is empty after reopening', (
    tester,
  ) async {
    final app = await testController(Identity('pc', '', ''), automatic: false);
    addTearDown(app.dispose);
    final clipboard = app.clipboard as FakeClipboard;
    clipboard.userCopy('while disabled');
    await tester.pump();
    expect(clipboard.readAttempts, 0);
    expect(app.historyEntries, isEmpty);

    await app.setHistoryEnabled(true);
    clipboard.userCopy('first');
    await tester.pump();
    clipboard.userCopy('password', private: true);
    await tester.pump();
    await app.copyInvitation('pairing code');
    await tester.pump();
    clipboard.userCopy('second');
    await tester.pump();
    expect(app.historyEntries.map((entry) => entry.text), ['second', 'first']);
    await app.copyHistoryEntry(app.historyEntries.last);
    await tester.pump();
    expect(clipboard.text, 'first');
    expect(clipboard.own, isTrue);
    expect(app.historyEntries.map((entry) => entry.text), ['second', 'first']);
    expect(app.preferences.getKeys(), contains('clipboardHistory'));
    for (final key in app.preferences.getKeys()) {
      expect(
        app.preferences.get(key),
        isNot(anyOf('first', 'second', 'password')),
      );
    }

    final reopened = AppController(
      identity: app.identity,
      trust: app.trust,
      clipboard: FakeClipboard()..text = 'first',
      discovery: FakeDiscovery(),
      preferences: app.preferences,
    );
    addTearDown(reopened.dispose);
    await reopened.initialize(discover: false, loadInterfaces: false);
    expect(reopened.historyEnabled, isTrue);
    expect(reopened.historyEntries, isEmpty);
    await app.setHistoryEnabled(false);
    expect(app.historyEntries, isEmpty);
  });

  testWidgets('clear and pause reject pending history reads', (tester) async {
    final app = await testController(Identity('pc', '', ''), automatic: false);
    addTearDown(app.dispose);
    final clipboard = app.clipboard as FakeClipboard;
    await app.setHistoryEnabled(true);
    clipboard.userCopy('saved');
    await tester.pump();
    expect(app.historyEntries, hasLength(1));

    final gate = Completer<void>();
    clipboard.readGate = gate;
    clipboard.userCopy('pending');
    await tester.pump();
    app.clearHistory();
    gate.complete();
    await tester.pump();
    expect(app.historyEntries, isEmpty);

    await app.setPaused(true, duration: const Duration(minutes: 5));
    clipboard.userCopy('paused');
    await tester.pump();
    expect(app.historyEntries, isEmpty);
    await tester.pump(const Duration(minutes: 5));
    expect(app.paused, isFalse);
    clipboard.userCopy('after pause');
    await tester.pump();
    expect(app.historyEntries.single.text, 'after pause');
    app.clearHistory();
  });

  testWidgets('HistoryDialog copies first matching entry on Enter', (
    tester,
  ) async {
    final app = await testController(Identity('pc', '', ''), automatic: false);
    addTearDown(app.dispose);
    final clipboard = app.clipboard as FakeClipboard;
    await app.setHistoryEnabled(true);
    clipboard.userCopy('alpha snippet');
    await tester.pump();
    clipboard.userCopy('beta snippet');
    await tester.pump();
    clipboard.userCopy('alphabet soup');
    await tester.pump();

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => HistoryDialog(controller: app),
              ),
              child: const Text('Open history'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open history'));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryDialog), findsOneWidget);

    // Filter to entries matching "beta" and submit with Enter.
    await tester.enterText(find.byType(TextField), 'beta');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(clipboard.text, 'beta snippet');
    expect(find.byType(HistoryDialog), findsNothing);
  });

  testWidgets('HistoryDialog copies tapped row and closes', (tester) async {
    final app = await testController(Identity('pc', '', ''), automatic: false);
    addTearDown(app.dispose);
    final clipboard = app.clipboard as FakeClipboard;
    await app.setHistoryEnabled(true);
    clipboard.userCopy('older row item');
    await tester.pump();
    clipboard.userCopy('newer row item');
    await tester.pump();

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => HistoryDialog(controller: app),
              ),
              child: const Text('Open history'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open history'));
    await tester.pumpAndSettle();

    // Tap the ListTile row text directly rather than the trailing IconButton.
    await tester.tap(find.text('older row item'));
    await tester.pumpAndSettle();

    expect(clipboard.text, 'older row item');
    expect(find.byType(HistoryDialog), findsNothing);
    for (final key in app.preferences.getKeys()) {
      expect(
        app.preferences.get(key),
        isNot(anyOf('older row item', 'newer row item')),
      );
    }
  });
}
