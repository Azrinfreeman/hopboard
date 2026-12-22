import 'package:flutter/material.dart';

import '../../app/controller.dart';
import '../../core/protocol.dart';
import 'clipboard_history.dart';

class HistoryDialog extends StatefulWidget {
  const HistoryDialog({super.key, required this.controller});

  final AppController controller;

  @override
  State<HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<HistoryDialog> {
  String _query = '';
  String? _error;
  bool _copying = false;

  String _preview(String text) {
    if (text.length <= 240) {
      return text;
    }
    return '${String.fromCharCodes(text.runes.take(240))}…';
  }

  Future<void> _copy(HistoryEntry entry) async {
    setState(() {
      _copying = true;
      _error = null;
    });
    try {
      await widget.controller.copyHistoryEntry(entry);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } catch (failure) {
      if (!mounted) {
        return;
      }
      setState(() {
        _copying = false;
        _error = failure is SessionException
            ? failure.message
            : 'Could not copy this entry. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final entries = widget.controller.historyEntries;
      final matches = entries
          .where((entry) => entry.text.toLowerCase().contains(_query))
          .toList();
      return AlertDialog(
        scrollable: true,
        title: const Text('Clipboard history'),
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Search copied text',
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
                onSubmitted: (_) {
                  if (!_copying && matches.isNotEmpty) {
                    _copy(matches.first);
                  }
                },
              ),
              const SizedBox(height: 12),
              if (_error case final error?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (matches.isEmpty)
                Text(
                  entries.isEmpty
                      ? 'No recent text copies.'
                      : 'No matching copies.',
                )
              else
                for (final entry in matches)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: _copying ? null : () => _copy(entry),
                    title: Text(
                      _preview(entry.text),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: 'Copy history entry',
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: _copying ? null : () => _copy(entry),
                    ),
                  ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: entries.isEmpty ? null : widget.controller.clearHistory,
            child: const Text('Clear history'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      );
    },
  );
}
