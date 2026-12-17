String contact(Map c) => c['title']
    .toString()
    .replaceAll('_', ' ')
    .replaceFirst(RegExp(r'(?:\s*-\s*|\s+)\d{10,14}$'), '')
    .trim();
String speakerOwner(String? speaker, String? me) {
  if (me == null || !['Speaker 1', 'Speaker 2', 'Both'].contains(speaker))
    return 'Review';
  return speaker == 'Both' || speaker == me ? 'Mine' : 'Waiting on';
}

String unclear(Map t) {
  if (t.containsKey('uncertain_time')) return t['uncertain_time'] ?? '';
  final q = t['evidence'] ?? '';
  if (RegExp(r'\b(am|pm|shaam|sham|subah|raat|morning|evening)\b',
          caseSensitive: false)
      .hasMatch(q)) return '';
  final m =
      RegExp(r'\b(1[012]|[1-9])(?::([0-5]\d))?\s*baje', caseSensitive: false)
          .firstMatch(q);
  return m == null ? '' : '${m[1]}:${m[2] ?? '00'}';
}

String effective(Map t) => t['confirmed'] ?? t['due'] ?? '';
Set<String> tokens(Map t) =>
    (t['topic']?.toString().trim().isNotEmpty == true ? t['topic'] : t['task'])
        .toString()
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) =>
            w.isNotEmpty &&
            !{
              'the',
              'a',
              'an',
              'send',
              'deliver',
              'delivery',
              'submit',
              'join',
              'arrange',
              'reschedule',
              'rescheduled',
              'update',
              'cancel',
              'cancelled',
              'for',
              'to',
              'my',
              'our',
              'new'
            }.contains(w))
        .toSet();
bool matches(Map a, Map b) {
  final x = tokens(a), y = tokens(b);
  return x.isNotEmpty && x.length == y.length && x.containsAll(y);
}

// Derive the history on every read. Earlier call notes remain unchanged.
List<(Map, Map)> timeline(List<Map> calls) {
  final all = <(Map, Map)>[];
  for (final c in calls.reversed) {
    final who = contact(c).toLowerCase();
    for (final t in c['items']) {
      t.remove('_past');
      t.remove('_old');
      t.remove('_closed');
      final update =
          ['rescheduled', 'completed', 'cancelled'].contains(t['change']);
      if (update &&
          who.isNotEmpty &&
          !{'unknown', 'private', 'unknown caller'}.contains(who)) {
        final options = all
            .where((r) =>
                r.$1['key'] != c['key'] &&
                contact(r.$1).toLowerCase() == who &&
                r.$2['_old'] != true &&
                r.$2['done'] != true &&
                r.$2['_closed'] != true &&
                matches(r.$2, t))
            .toList();
        if (options.length == 1) {
          final old = options.single.$2;
          old['_old'] = true;
          t['_past'] = [...?old['_past'], effective(old)];
        }
      }
      if (['cancelled', 'completed'].contains(t['change'])) t['_closed'] = true;
      all.add((c, t));
    }
  }
  return all.reversed.where((r) => r.$2['_old'] != true).toList();
}
