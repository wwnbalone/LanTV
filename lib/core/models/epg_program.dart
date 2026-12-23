/// XMLTV `<channel>` entry.
class EpgChannel {
  const EpgChannel({
    required this.epgId,
    required this.displayNames,
    this.iconUrl = '',
  });

  final String epgId;
  final List<String> displayNames;
  final String iconUrl;
}

enum ProgramStatus { past, live, upcoming }

/// XMLTV `<programme>` entry stored in SQLite with UTC timestamps.
class EpgProgram {
  const EpgProgram({
    this.id,
    required this.subscriptionId,
    required this.epgChannelId,
    required this.title,
    this.description = '',
    required this.startUtc,
    required this.endUtc,
  });

  final int? id;
  final int subscriptionId;
  final String epgChannelId;
  final String title;
  final String description;
  final DateTime startUtc;
  final DateTime endUtc;

  Duration get duration {
    final diff = endUtc.difference(startUtc);
    return diff.isNegative ? Duration.zero : diff;
  }

  ProgramStatus statusAt(DateTime nowUtc) {
    final now = nowUtc.toUtc();
    if (!now.isBefore(endUtc)) return ProgramStatus.past;
    if (!now.isBefore(startUtc) && now.isBefore(endUtc)) {
      return ProgramStatus.live;
    }
    return ProgramStatus.upcoming;
  }

  bool isCatchupEligible(DateTime nowUtc, {int catchupDays = 7}) {
    final now = nowUtc.toUtc();
    final earliest = now.subtract(Duration(days: catchupDays));
    return startUtc.isBefore(now) && endUtc.isAfter(earliest);
  }

  double progressAt(DateTime nowUtc) {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    final elapsedMs = nowUtc.toUtc().difference(startUtc).inMilliseconds;
    return (elapsedMs / totalMs).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toDbMap() => {
        'subscription_id': subscriptionId,
        'epg_channel_id': epgChannelId,
        'title': title,
        'description': description,
        'start_ms': startUtc.toUtc().millisecondsSinceEpoch,
        'end_ms': endUtc.toUtc().millisecondsSinceEpoch,
      };

  factory EpgProgram.fromDbMap(Map<String, dynamic> map) {
    return EpgProgram(
      id: map['id'] as int?,
      subscriptionId: (map['subscription_id'] as int?) ?? 0,
      epgChannelId: (map['epg_channel_id'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      description: (map['description'] as String?) ?? '',
      startUtc: DateTime.fromMillisecondsSinceEpoch(
        (map['start_ms'] as int?) ?? 0,
        isUtc: true,
      ),
      endUtc: DateTime.fromMillisecondsSinceEpoch(
        (map['end_ms'] as int?) ?? 0,
        isUtc: true,
      ),
    );
  }
}
