import 'commitments.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const blue = Color(0xff0024cd);
void main() => runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
        fontFamily: 'Inter',
        outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xffd7defc)),
                backgroundColor: const Color(0xfff4f6ff),
                padding: const EdgeInsets.symmetric(horizontal: 15),
                textStyle: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600))),
        colorScheme:
            ColorScheme.fromSeed(seedColor: blue).copyWith(primary: blue),
        canvasColor: Colors.white,
        dividerColor: line,
        scaffoldBackgroundColor: Colors.white),
    home: const Home()));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  static const bridge = MethodChannel('aftercall');
  Map state = {};
  int page = 0;
  late Timer timer;
  Future<void> sync([String action = 'read', Map? args]) async {
    final next = await bridge.invokeMethod<Map>(action, args) ?? {};
    if (mounted && next.toString() != state.toString())
      setState(() => state = next);
  }

  @override
  void initState() {
    super.initState();
    sync();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => sync());
  }

  @override
  void dispose() {
    tick?.cancel();
    timer.cancel();
    super.dispose();
  }

  Future<void> setup() async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Process new recordings?'),
                content: const Text(
                    'Android will request audio access. AfterCall checks Music/Recordings/Call Recordings/ for new MP3s. Each new recording goes via the selected backend (USB Mac or Vercel) to Google Gemini, which may use free-tier data to improve its products. Use only fictional test calls with everyone’s consent. Notes stay on this phone. Stop monitoring before private calls.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('I agree'))
                ]));
    if (yes == true) await sync('enable');
  }

  String query = '', group = 'Mine';
  bool search = false, closed = false;
  String? selected;
  Map? audio;
  Timer? tick;
  Future<void> player(String op, [Map? args]) async {
    try {
      final v = await bridge.invokeMethod<List>(op, args);
      if (mounted && selected != null && v != null)
        setState(() => audio = {'pos': v[0], 'len': v[1], 'on': v[2]});
    } on PlatformException {
      tick?.cancel();
      if (mounted) setState(() => audio = null);
    }
  }

  void go(int p, [Map? call]) {
    tick?.cancel();
    bridge.invokeMethod('release');
    setState(() {
      transcript = false;
      selected = call?['key'];
      page = p;
      query = '';
      search = false;
      audio = null;
    });
    if (call != null) {
      player('listen', {'key': selected});
      tick = Timer.periodic(const Duration(milliseconds: 400), (_) {
        if (audio?['on'] == true) player('position');
      });
    }
  }

  void save(Map c, Map t, {String? owner}) {
    if (owner != null) {
      t['manual'] = true;
      t['owner'] = owner;
      group = owner;
    } else {
      t['done'] = t['done'] != true;
    }
    persist(c);
  }

  void persist(Map c) {
    final copy = {
      ...c,
      'items': [
        for (final Map t in c['items'])
          Map.fromEntries(
              t.entries.where((e) => !e.key.toString().startsWith('_')))
      ]
    };
    sync('save', {'key': c['key'], 'data': jsonEncode(copy)});
  }

  Widget identity(Map c) {
    final speakers = RegExp(r'Speaker [12](?=:)')
        .allMatches(c['transcript'])
        .map((m) => m[0]!)
        .toSet();
    if (speakers.isEmpty) return const SizedBox.shrink();
    return panel([
      h('Which speaker are you?', 16),
      const SizedBox(height: 6),
      Wrap(spacing: 9, children: [
        for (final label in speakers)
          ChoiceChip(
              label: Text(label),
              selected: c['me'] == label,
              onSelected: (v) {
                c['me'] = v ? label : null;
                for (final t in c['items']) {
                  if (t['manual'] == true) continue;
                  var role = t['responsible'];
                  if (role == null && speakers.length == 1) {
                    final q = t['evidence'].toString().toLowerCase();
                    if (RegExp(r'\b(main|mai|i will)\b').hasMatch(q))
                      role = label;
                    if (RegExp(r'\b(bhej dena|please send)\b').hasMatch(q))
                      role = label == 'Speaker 1' ? 'Speaker 2' : 'Speaker 1';
                  }
                  t['owner'] = speakerOwner(role, c['me']);
                }
                persist(c);
              })
      ])
    ]);
  }

  String deadline(Map t) {
    final u = unclear(t);
    if (t['confirmed'] != null || u.isEmpty) return when(effective(t));
    return "${when(t['due'])} · $u${u.contains(':') ? ' (AM/PM?)' : ''}";
  }

  Widget timing(Map c, Map t) {
    final u = unclear(t);
    final d = DateTime.tryParse(t['due']);
    if (!u.contains(':') || d == null) return const SizedBox.shrink();
    return Wrap(spacing: 10, children: [
      for (final add in [0, 12])
        TextButton(
            onPressed: () {
              final parts = u.split(':');
              final hour = int.tryParse(parts.first);
              final minute = int.tryParse(parts.last);
              if (hour == null || minute == null) return;
              t['confirmed'] =
                  DateTime(d.year, d.month, d.day, hour % 12 + add, minute)
                      .toIso8601String();
              persist(c);
            },
            child: Text('$u ${add == 0 ? "AM" : "PM"}'))
    ]);
  }

  void settings(bool on) => showModalBottomSheet(
      isScrollControlled: true,
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
              child: ListView(shrinkWrap: true, children: [
            ListTile(
                title: h('Recording settings', 22),
                subtitle: Text(on
                    ? (state['cloud'] == true
                        ? 'Monitoring new MP3s · Cloud'
                        : 'Monitoring new MP3s · USB')
                    : 'Monitoring off')),
            if (state['paired'] == true)
              SwitchListTile(
                  value: state['cloud'] == true,
                  title: const Text('Cloud processing'),
                  subtitle: const Text(
                      'Send pending and new test recordings via Vercel to Gemini. 4 MB limit. Use only with consent.'),
                  onChanged: (v) async {
                    Navigator.pop(ctx);
                    await sync(v ? 'cloud' : 'local');
                    if (on) await sync('retry');
                  }),
            ListTile(
                leading: Icon(on ? Icons.pause : Icons.play_arrow),
                title: Text(on ? 'Stop monitoring' : 'Set up monitoring'),
                onTap: () {
                  Navigator.pop(ctx);
                  on ? sync('stop') : setup();
                }),
            if (on)
              ListTile(
                  leading: const Icon(Icons.sync_alt),
                  title: Text((state['liveUntil'] ?? 0) >
                          DateTime.now().millisecondsSinceEpoch
                      ? 'End live sync'
                      : 'Start live sync · 30 min'),
                  subtitle: const Text(
                      'Checks new recordings every 5 seconds while connected. Normal monitoring continues afterwards.'),
                  onTap: () {
                    Navigator.pop(ctx);
                    sync((state['liveUntil'] ?? 0) >
                            DateTime.now().millisecondsSinceEpoch
                        ? 'endLive'
                        : 'live');
                  }),
            if (on)
              ListTile(
                  leading: const Icon(Icons.sync),
                  title: const Text('Check now'),
                  onTap: () {
                    Navigator.pop(ctx);
                    sync('retry');
                  }),
            ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Clear local notes'),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (await showDialog<bool>(
                          context: context,
                          builder: (a) => AlertDialog(
                                  title: const Text('Stop and erase notes?'),
                                  content: const Text(
                                      'Original recordings stay in ODialer.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () => Navigator.pop(a),
                                        child: const Text('Cancel')),
                                    TextButton(
                                        onPressed: () => Navigator.pop(a, true),
                                        child: const Text('Erase notes'))
                                  ])) ==
                      true) {
                    go(0);
                    sync('clear');
                  }
                })
          ])));
  Widget panel(List<Widget> children,
          {Color color = Colors.white, double pad = 15}) =>
      Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 14),
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(
              color: color,
              border: Border.all(color: color == Colors.white ? line : color),
              borderRadius: BorderRadius.circular(18)),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children));
  Widget action(String title, VoidCallback fn) => FilledButton(
      style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      onPressed: fn,
      child: h(title, 17, Colors.white));
  Widget hero(Map? c, Map? t, bool on) {
    final due = t == null ? '' : deadline(t);
    final review = t?['owner'] == 'Review';
    return panel([
      Row(children: [
        const Icon(Icons.schedule, color: Colors.white),
        const SizedBox(width: 8),
        h(
            t == null
                ? 'AfterCall'
                : review
                    ? 'Needs review'
                    : due.startsWith('Today')
                        ? 'Due today'
                        : 'Upcoming',
            17,
            Colors.white)
      ]),
      gap,
      h(t?['task'] ?? (on ? 'You’re all caught up' : 'Connect ODialer'), 23,
          Colors.white),
      const SizedBox(height: 6),
      Text(
          c == null
              ? (on
                  ? 'Monitoring new recordings'
                  : 'Turn calls into follow-ups')
              : '${name(c)} · $due',
          style: const TextStyle(color: Colors.white, fontSize: 16)),
      gap,
      FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: blue,
              minimumSize: const Size(0, 45)),
          onPressed: () {
            if (t == null) {
              on ? settings(on) : setup();
            } else if (review) {
              group = 'Review';
              closed = false;
              go(2);
            } else {
              save(c!, t);
            }
          },
          icon: Icon(t == null
              ? Icons.settings_outlined
              : review
                  ? Icons.arrow_forward
                  : Icons.check),
          label: h(
              t == null
                  ? (on ? 'Settings' : 'Set up')
                  : review
                      ? 'Review task'
                      : t['owner'] == 'Mine'
                          ? 'Mark done'
                          : 'Mark received',
              16,
              blue))
    ], color: blue, pad: 20);
  }

  Widget row(Map c, int i) => InkWell(
      onTap: () => go(page, c),
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 17),
          child: Row(children: [
            avatar(c, i),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Row(children: [
                    Expanded(child: h(name(c), 16.5)),
                    Text(when(c['date'], short: true),
                        style: const TextStyle(color: muted, fontSize: 13))
                  ]),
                  const SizedBox(height: 4),
                  Text(c['summary'],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, height: 1.4, color: muted))
                ]))
          ])));
  Widget assignments(Map c, Map t) => Wrap(spacing: 10, children: [
        for (final s in ['Mine', 'Waiting on'])
          OutlinedButton(
              onPressed: () => save(c, t, owner: s),
              child: Text(s == 'Mine' ? 'My task' : 'Their promise'))
      ]);
  Widget follow(Map c, Map t) => panel([
        h(t['task'], 20),
        gap,
        Row(children: [
          avatar(c, 0, 18),
          const SizedBox(width: 9),
          Expanded(child: h(name(c), 15)),
          const SizedBox(width: 10),
          const Icon(Icons.calendar_today_outlined, size: 15, color: muted),
          const SizedBox(width: 6),
          Flexible(
              child: Text(deadline(t),
                  style: const TextStyle(fontSize: 13),
                  textAlign: TextAlign.end))
        ]),
        gap,
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
              padding: EdgeInsets.only(top: 5, right: 12),
              child: Icon(Icons.circle, size: 13, color: blue)),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('Recorded · ${when(c['date'])}'),
                for (final prev in t['_past'] ?? [])
                  Text(when(prev),
                      style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: muted)),
                h(deadline(t), 18, blue),
                timing(c, t),
                if (t['evidence'] != '')
                  Text('“${t['evidence']}”',
                      style: const TextStyle(color: muted))
              ]))
        ]),
        gap,
        const Divider(color: line),
        TextButton.icon(
            onPressed: () => go(2, c),
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('Review call')),
        if (t['_closed'] == true)
          h(t['change'], 15)
        else if (group == 'Review' && !closed)
          assignments(c, t)
        else
          action(
              closed
                  ? 'Reopen'
                  : group == 'Mine'
                      ? 'Mark done'
                      : 'Mark received',
              () => save(c, t))
      ], pad: 18);
  bool transcript = false;
  Widget playback(Map c) {
    final a = audio;
    return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: const Color(0xffe8edff),
            borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          IconButton.filled(
              onPressed: () => a == null
                  ? player('listen', {'key': c['key']})
                  : player('toggle'),
              icon: Icon(a?['on'] == true ? Icons.pause : Icons.play_arrow)),
          Expanded(
              child: a == null
                  ? const Center(child: Text('Tap to load recording'))
                  : LayoutBuilder(
                      builder: (_, b) => GestureDetector(
                          onTapDown: (d) => player('seek', {
                                'ms':
                                    (d.localPosition.dx / b.maxWidth * a['len'])
                                        .round()
                              }),
                          child: SizedBox(
                              height: 45,
                              child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceEvenly,
                                  children: [
                                    for (int i = 0; i < 49; i++)
                                      Container(
                                          width: 2.6,
                                          height: 6.0 + ((i * i + 13 * i) % 31),
                                          color: i / 49 < a['pos'] / a['len']
                                              ? ink
                                              : blue)
                                  ]))))),
          if (a != null) Text(clock(a['pos'] == 0 ? a['len'] : a['pos']))
        ]));
  }

  Widget details(Map c) {
    final items = c['items'] as List;
    return Scaffold(
        appBar: AppBar(
            backgroundColor: Colors.white,
            leading: BackButton(onPressed: () => go(page)),
            title: h('Call details', 21),
            actions: [
              IconButton(
                  onPressed: () => settings(state.containsKey('since')),
                  icon: const Icon(Icons.more_horiz))
            ]),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Center(child: avatar(c, 0, 39)),
          gap,
          Center(child: h(name(c), 24)),
          Center(
              child: Text(when(c['date']),
                  style: const TextStyle(fontSize: 16, color: muted))),
          gap,
          playback(c),
          gap,
          Row(children: [
            for (final s in ['Summary', 'Transcript'])
              Expanded(
                  child: InkWell(
                      onTap: () =>
                          setState(() => transcript = s == 'Transcript'),
                      child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              border: Border(
                                  bottom: BorderSide(
                                      color: (s == 'Transcript') == transcript
                                          ? blue
                                          : line,
                                      width: 3))),
                          child: h(
                              s,
                              17,
                              (s == 'Transcript') == transcript
                                  ? blue
                                  : muted))))
          ]),
          gap,
          if (transcript) identity(c),
          if (transcript)
            for (final turn in c['transcript']
                .toString()
                .split(RegExp(r'\n+|(?=Speaker \d+:)'))
                .where((String t) => t.trim().isNotEmpty)) ...[
              if (turn.startsWith(RegExp(r'^Speaker \d+:')))
                h(turn.split(':').first, 14, blue),
              const SizedBox(height: 5),
              SelectableText(turn.replaceFirst(RegExp(r'^Speaker \d+:\s*'), ''),
                  style:
                      const TextStyle(fontSize: 16, height: 1.55, color: ink)),
              gap
            ]
          else
            SelectableText(c['summary'],
                style: const TextStyle(fontSize: 16, height: 1.55, color: ink)),
          if (!transcript)
            for (final owner in ['Mine', 'Waiting on', 'Review'])
              if (items.any((t) => t['owner'] == owner)) ...[
                gap,
                h(
                    owner == 'Mine'
                        ? 'My tasks'
                        : owner == 'Review'
                            ? 'Needs review'
                            : 'Waiting on ${name(c)}',
                    18),
                const SizedBox(height: 12),
                for (final t in items.where((t) => t['owner'] == owner))
                  panel([
                    Row(children: [
                      if (t['owner'] == 'Waiting on')
                        const Padding(
                            padding: EdgeInsets.only(right: 12),
                            child: Icon(Icons.send_outlined))
                      else
                        Checkbox(
                            value: t['done'] == true,
                            onChanged: (_) => save(c, t)),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            h(t['task'], 16),
                            Text(deadline(t),
                                style: TextStyle(
                                    color: t['owner'] == 'Mine'
                                        ? Colors.deepOrange
                                        : muted))
                          ]))
                    ]),
                    if (t['_old'] == true)
                      const Text('Updated in a later call')
                    else if (t['_closed'] == true)
                      Text(t['change'])
                    else
                      timing(c, t),
                    if (t['responsible'] != null &&
                        t['responsible'] != 'Unknown')
                      Text('Assigned to: ${t["responsible"]}',
                          style: const TextStyle(color: muted)),
                    if (t['owner'] == 'Review' &&
                        t['_old'] != true &&
                        t['_closed'] != true) ...[
                      const SizedBox(height: 6),
                      Center(child: assignments(c, t))
                    ]
                  ])
              ]
        ]),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(18),
                child: action('View follow-ups', () {
                  if (items.isNotEmpty) {
                    group = items.first['owner'];
                    closed = items.first['done'] == true;
                  }
                  go(2);
                }))));
  }

  @override
  Widget build(BuildContext context) {
    final on = state.containsKey('since');
    final keys = state.keys
        .whereType<String>()
        .where((s) => s.startsWith('call:'))
        .toList()
      ..sort((a, b) => b.compareTo(a));
    final calls = [
      for (final k in keys) {...jsonDecode(state[k]) as Map, 'key': k}
    ];
    final tasks = timeline(calls);
    final open = tasks
        .where((r) => r.$2['done'] != true && r.$2['_closed'] != true)
        .toList()
      ..sort((a, b) => rank(a.$2).compareTo(rank(b.$2)));
    final visible = tasks.where((r) =>
        r.$2['owner'] == group &&
        (r.$2['done'] == true || r.$2['_closed'] == true) == closed);
    final filtered = calls
        .where((c) => '${name(c)} ${c['summary']} ${c['transcript']}'
            .toLowerCase()
            .contains(query.toLowerCase()))
        .toList();
    final call = calls.where((c) => c['key'] == selected).firstOrNull;
    return PopScope(
        canPop: call == null && page == 0,
        onPopInvokedWithResult: (did, _) {
          if (!did) go(call == null ? 0 : page);
        },
        child: call != null
            ? details(call)
            : Scaffold(
                body: SafeArea(
                    child: ListView(
                        key: ValueKey(page),
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                        children: [
                      if (page == 0) ...[
                        Row(children: [
                          const Icon(Icons.graphic_eq, color: blue, size: 32),
                          const SizedBox(width: 5),
                          Expanded(child: h('AfterCall', 24)),
                          IconButton(
                              onPressed: () => settings(on),
                              icon:
                                  const Icon(Icons.settings_outlined, size: 27))
                        ]),
                        gap,
                        h('Today', 31),
                        gap,
                        hero(open.firstOrNull?.$1, open.firstOrNull?.$2, on),
                        if (state['error'] != null)
                          panel([
                            Row(children: [
                              const Icon(Icons.cloud_off_outlined,
                                  size: 19, color: muted),
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Text(state['error'],
                                      style: const TextStyle(
                                          fontSize: 13, height: 1.4))),
                              TextButton(
                                  onPressed: () => sync('retry'),
                                  child: const Text('Retry'))
                            ])
                          ], pad: 8, color: const Color(0xfffff6e7))
                      ],
                      if (page != 2) ...[
                        Row(children: [
                          Expanded(
                              child: h(page == 0 ? 'Recent calls' : 'Calls',
                                  page == 0 ? 22 : 30)),
                          IconButton(
                              onPressed: () => setState(() {
                                    search = !search;
                                    query = '';
                                  }),
                              icon: Icon(search ? Icons.close : Icons.search,
                                  size: 28))
                        ]),
                        if (search)
                          TextField(
                              autofocus: true,
                              onChanged: (v) => setState(() => query = v),
                              decoration: const InputDecoration(
                                  hintText: 'Search calls and transcripts')),
                        if (filtered.isEmpty)
                          const Text('No matching calls yet.'),
                        for (int i = 0; i < filtered.length; i++) ...[
                          row(filtered[i], i),
                          const Divider(color: line, height: 1)
                        ]
                      ] else ...[
                        Row(children: [
                          Expanded(child: h('Follow-ups', 31)),
                          IconButton(
                              tooltip:
                                  closed ? 'Show pending' : 'Show completed',
                              onPressed: () => setState(() => closed = !closed),
                              icon: const Icon(Icons.tune))
                        ]),
                        gap,
                        Container(
                            decoration: BoxDecoration(
                                border: Border.all(color: line),
                                borderRadius: BorderRadius.circular(14)),
                            child: Row(children: [
                              for (final s in [
                                'Mine',
                                'Waiting on',
                                if (tasks.any((r) => r.$2['owner'] == 'Review'))
                                  'Review'
                              ])
                                Expanded(
                                    child: InkWell(
                                        onTap: () => setState(() => group = s),
                                        child: Container(
                                            alignment: Alignment.center,
                                            height: 47,
                                            decoration: BoxDecoration(
                                                color: s == group ? blue : null,
                                                borderRadius:
                                                    BorderRadius.circular(13)),
                                            child: h(
                                                s,
                                                15,
                                                s == group
                                                    ? Colors.white
                                                    : ink))))
                            ])),
                        gap,
                        h(closed ? 'COMPLETED' : 'UPCOMING', 13, muted),
                        gap,
                        if (visible.isEmpty)
                          const Text('No follow-ups in this view.'),
                        for (final r in visible) follow(r.$1, r.$2)
                      ]
                    ])),
                bottomNavigationBar: BottomNavigationBar(
                    currentIndex: page,
                    selectedFontSize: 12,
                    unselectedFontSize: 12,
                    selectedLabelStyle:
                        const TextStyle(fontWeight: FontWeight.w600),
                    onTap: (p) {
                      if (p == 2) {
                        group = open.firstOrNull?.$2['owner'] ?? 'Mine';
                        closed = false;
                      }
                      go(p);
                    },
                    selectedItemColor: blue,
                    unselectedItemColor: ink,
                    backgroundColor: Colors.white,
                    elevation: 6,
                    items: const [
                      BottomNavigationBarItem(
                          icon: Icon(Icons.home_outlined),
                          activeIcon: Icon(Icons.home_rounded),
                          label: 'Home'),
                      BottomNavigationBarItem(
                          icon: Icon(Icons.phone_outlined), label: 'Calls'),
                      BottomNavigationBarItem(
                          icon: Icon(Icons.check_box_outlined),
                          activeIcon: Icon(Icons.check_box),
                          label: 'Follow-ups')
                    ])));
  }
}

const ink = Color(0xff10121b),
    muted = Color(0xff505465),
    line = Color(0xffdfe2ed),
    gap = SizedBox(height: 18);
Widget h(String s, double size, [Color color = ink]) => Text(s,
    style: TextStyle(
        fontSize: size,
        fontWeight: size >= 23 ? FontWeight.w700 : FontWeight.w600,
        fontVariations: [
          FontVariation(
              'wght',
              size >= 23
                  ? 720
                  : size >= 19
                      ? 670
                      : size >= 15
                          ? 600
                          : 550)
        ],
        letterSpacing: size >= 20 ? -size * .035 : -size * .014,
        color: color,
        height: 1.22));
String name(Map c) => contact(c);
Widget avatar(Map c, int i, [double radius = 23]) => CircleAvatar(
    radius: radius,
    backgroundColor: const [
      Color(0xffdbe0ff),
      Color(0xffffddc8),
      Color(0xffc4f5e3)
    ][i % 3],
    child: h(
        name(c)
            .split(' ')
            .where((s) => s.isNotEmpty)
            .take(2)
            .map((s) => s.characters.first.toUpperCase())
            .join(),
        radius * .7));
String clock(int ms) =>
    '${(ms ~/ 60000).toString().padLeft(2, '0')}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
int rank(Map t) =>
    DateTime.tryParse(effective(t))?.millisecondsSinceEpoch ?? 900000000000000;
String when(String? value, {bool short = false}) {
  if (value == null || value.trim().isEmpty) return 'No deadline';
  final d = DateTime.tryParse(value)?.toLocal();
  if (d == null) return value;
  final days = DateUtils.dateOnly(d)
      .difference(DateUtils.dateOnly(DateTime.now()))
      .inDays;
  final day = switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ =>
      '${d.day} ${"Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(" ")[d.month - 1]}'
  };
  final time =
      '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? "PM" : "AM"}';
  return short
      ? (days == 0 ? time : day)
      : value.length <= 10
          ? day
          : '$day · $time';
}
