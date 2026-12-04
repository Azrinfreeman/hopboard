import 'dart:async';

import '../../core/protocol.dart';

class HistoryEntry {
  const HistoryEntry._(this.text, this._expiresAt);

  final String text;
  final Duration _expiresAt;
}

/// Short-lived text copies owned by this process.
class ClipboardHistory {
  ClipboardHistory({required this.onChange, Duration Function()? now}) {
    _now = now ?? (() => _clock.elapsed);
  }

  static const capacity = 25;
  static const lifetime = Duration(minutes: 5);

  final void Function() onChange;
  final _clock = Stopwatch()..start();
  late final Duration Function() _now;
  final _entries = <HistoryEntry>[];
  Timer? _expiry;

  List<HistoryEntry> get entries {
    final now = _now();
    return [
      for (final entry in _entries)
        if (entry._expiresAt > now) entry,
    ];
  }

  bool contains(HistoryEntry entry) =>
      _entries.contains(entry) && entry._expiresAt > _now();

  void record(String text) {
    try {
      validText(text);
    } on FormatException {
      return;
    }
    final now = _now();
    _entries.removeWhere(
      (entry) => entry._expiresAt <= now || entry.text == text,
    );
    _entries.insert(0, HistoryEntry._(text, now + lifetime));
    if (_entries.length > capacity) {
      _entries.removeLast();
    }
    _scheduleExpiry();
    onChange();
  }

  void clear() {
    _expiry?.cancel();
    _expiry = null;
    if (_entries.isEmpty) {
      return;
    }
    _entries.clear();
    onChange();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    if (_entries.isEmpty) {
      return;
    }
    _expiry = Timer(_entries.last._expiresAt - _now(), () {
      final now = _now();
      _entries.removeWhere((entry) => entry._expiresAt <= now);
      _scheduleExpiry();
      onChange();
    });
  }
}
