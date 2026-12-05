/// When to ask for a store rating: only after a daily report has gone out
/// (a moment the user just got value), never on the first day, at most three
/// times, and never again once they rated or said no thanks.
library;

const ratingSentKey = 'rating_sent_count';
const ratingAskedKey = 'rating_asked';

/// Reports that must have been sent before the first ask.
const ratingAfterReports = 3;

/// Days to wait after "Not now".
const ratingRetryDays = 30;

/// At most this many asks in the app's life.
const ratingMaxAsks = 3;

/// `asked` is "count|lastDay|done" as stored; `lastDay` is an ISO date.
class RatingState {
  const RatingState({this.asks = 0, this.lastAsk, this.done = false});
  final int asks;
  final DateTime? lastAsk;
  final bool done;

  static RatingState parse(String? raw) {
    if (raw == null || raw.isEmpty) return const RatingState();
    final p = raw.split('|');
    return RatingState(
      asks: int.tryParse(p[0]) ?? 0,
      lastAsk: p.length > 1 && p[1].isNotEmpty ? DateTime.tryParse(p[1]) : null,
      done: p.length > 2 && p[2] == '1',
    );
  }

  String encode() => '$asks|${lastAsk == null ? '' : lastAsk!.toIso8601String().substring(0, 10)}|${done ? 1 : 0}';
}

bool shouldAskForRating({required int reportsSent, required RatingState state, required DateTime now}) {
  if (state.done || state.asks >= ratingMaxAsks) return false;
  if (reportsSent < ratingAfterReports) return false;
  final last = state.lastAsk;
  if (last == null) return true;
  return now.difference(last).inDays >= ratingRetryDays;
}
