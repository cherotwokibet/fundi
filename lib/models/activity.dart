/// One line of the admin audit log: who did what to what, and why.
class ActivityEntry {
  const ActivityEntry({
    required this.at,
    required this.action,
    required this.targetKind,
    this.actorPhone,
    this.targetId,
    this.targetName,
    this.fromValue,
    this.toValue,
    this.reason,
  });

  final DateTime at;

  /// The admin's number; null for the server's own jobs.
  final String? actorPhone;

  /// listing.added, listing.status, check.identity, person.added, ...
  final String action;

  /// listing | shop | person | complaint
  final String targetKind;
  final String? targetId;
  final String? targetName;
  final String? fromValue;
  final String? toValue;
  final String? reason;

  static String _word(String? v) => switch (v) {
    'approved' => 'live',
    'suspended' => 'paused',
    'pending' => 'waiting',
    'passed' => 'passed',
    'mobile_mechanic' => 'mobile mechanic',
    'national_id' => 'national ID',
    'selfie' => 'ID selfie',
    'rejected' => 'not upheld',
    null => '',
    _ => v.replaceAll('_', ' '),
  };

  /// What happened, in plain words: "Put Quack Garage live".
  String get summary {
    final name = targetName ?? 'a listing';
    return switch (action) {
      'listing.added' => 'Added $name (${_word(toValue)})',
      'listing.status' => switch (toValue) {
        'approved' => 'Put $name live',
        'suspended' => 'Paused $name',
        _ => 'Moved $name to ${_word(toValue)}',
      },
      'listing.garage' =>
        toValue == null
            ? '$name now works on their own'
            : 'Linked $name to $toValue',
      'document.added' => 'Added a ${_word(toValue)} photo for $name',
      'person.added' => 'Added ${toValue ?? 'someone'} to $name',
      'person.on' => 'Switched ${toValue ?? 'someone'} back on at $name',
      'person.off' => 'Switched off ${toValue ?? 'someone'} at $name',
      'shop.added' => 'Added the parts shop $name',
      'shop.status' =>
        toValue == 'active' ? 'Opened $name again' : 'Paused the shop $name',
      'complaint.decided' =>
        'Decided a complaint about $name: ${_word(toValue)}',
      'refund.paid' => 'Recorded a refund paid for $name ($toValue)',
      'demo.added' => 'Made a demo link for $name, ends $toValue',
      'demo.device' => 'Let $name open their demo on a new device',
      'demo.ended' => 'Ended the demo link for $name',
      _ when action.startsWith('check.') =>
        toValue == 'passed'
            ? 'Ticked the ${action.substring(6)} check for $name'
            : 'Unticked the ${action.substring(6)} check for $name',
      _ => '$action · $name',
    };
  }

  /// Who did it, for the list.
  String get who => actorPhone == null ? 'Fundi (automatic)' : '+$actorPhone';

  factory ActivityEntry.fromRow(Map<String, dynamic> r) => ActivityEntry(
    at: DateTime.parse(r['at'] as String).toLocal(),
    actorPhone: r['actor_phone'] as String?,
    action: r['action'] as String,
    targetKind: r['target_kind'] as String,
    targetId: r['target_id'] as String?,
    targetName: r['target_name'] as String?,
    fromValue: r['from_value'] as String?,
    toValue: r['to_value'] as String?,
    reason: r['reason'] as String?,
  );
}

class ActivityPage {
  const ActivityPage(this.rows, this.total);
  final List<ActivityEntry> rows;
  final int total;
}

/// Requests sent and taken on one day (Nairobi time).
typedef DayCount = ({DateTime day, int sent, int taken});
