import '../lib/commitments.dart';

void main() {
  Map call(String title, String change, String due, String key) => {
    'title': title,
    'key': key,
    'items': [
      <String, dynamic>{
        'topic': 'Atlas project report',
        'task': 'Deliver report',
        'change': change,
        'due': due,
      },
    ],
  };
  final a = call('Test -2612171400', 'new', 'Friday', 'a'),
      b = call('Test -2612171410', 'rescheduled', 'Tuesday', 'b'),
      c = call('Other', 'new', 'Monday', 'c');
  assert(timeline([b, c, a]).length == 2);
  assert(b['items'][0]['_past'].single == 'Friday');
  assert(timeline([b, c]).length == 2);
  assert(timeline([b, call('Test', 'new', 'Friday', 'z'), a]).length == 3);
  assert(
    timeline([call('Test', 'cancelled', '', 'x'), b, a]).single.$2['_closed'] ==
        true,
  );
  assert(speakerOwner('Speaker 1', 'Speaker 2') == 'Waiting on');
  assert(speakerOwner('Speaker 1', 'Speaker 1') == 'Mine');
  assert(speakerOwner('Unknown', 'Speaker 1') == 'Review');
  assert(unclear({'evidence': 'Tuesday ko 4 baje rakhte hai'}) == '4:00');
  print('Commitment checks passed');
}
