/// Rating prompt rules and the What's new gate.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/feedback/rating_rules.dart';
import 'package:fieldos_mobile/features/feedback/whats_new.dart';

void main() {
  final now = DateTime(2026, 12, 5);

  group('rating rules', () {
    test('not before the third sent report', () {
      expect(shouldAskForRating(reportsSent: 2, state: const RatingState(), now: now), isFalse);
      expect(shouldAskForRating(reportsSent: 3, state: const RatingState(), now: now), isTrue);
    });

    test('after Not now, waits 30 days; after rating, never', () {
      final asked = RatingState(asks: 1, lastAsk: DateTime(2026, 11, 20));
      expect(shouldAskForRating(reportsSent: 9, state: asked, now: now), isFalse);
      expect(shouldAskForRating(reportsSent: 9, state: asked, now: DateTime(2026, 12, 20)), isTrue);
      final done = RatingState(asks: 1, lastAsk: DateTime(2026, 1, 1), done: true);
      expect(shouldAskForRating(reportsSent: 99, state: done, now: now), isFalse);
    });

    test('at most three asks', () {
      final three = RatingState(asks: 3, lastAsk: DateTime(2025, 1, 1));
      expect(shouldAskForRating(reportsSent: 99, state: three, now: now), isFalse);
    });

    test('state survives storage, and junk reads as fresh', () {
      final s = RatingState(asks: 2, lastAsk: DateTime(2026, 12, 5), done: true);
      final back = RatingState.parse(s.encode());
      expect(back.asks, 2);
      expect(back.lastAsk, DateTime(2026, 12, 5));
      expect(back.done, isTrue);
      expect(RatingState.parse('x|y|z').asks, 0);
      expect(RatingState.parse(null).done, isFalse);
    });
  });

  group("what's new gate", () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.memory());
    tearDown(() => db.close());

    test('a brand-new install is marked seen and not shown', () async {
      expect(await shouldShowWhatsNew(db, existingUser: false), isFalse);
      expect(await db.settingsDao.get(whatsNewSeenKey), '$latestNotesId');
      expect(await shouldShowWhatsNew(db, existingUser: true), isFalse);
    });

    test('an existing user sees it until they have seen it', () async {
      expect(await shouldShowWhatsNew(db, existingUser: true), isTrue);
      expect(await shouldShowWhatsNew(db, existingUser: true), isTrue);
      await db.settingsDao.set(whatsNewSeenKey, '$latestNotesId');
      expect(await shouldShowWhatsNew(db, existingUser: true), isFalse);
    });

    test('there is at least one note to show', () {
      expect(releaseNotes(), isNotEmpty);
    });
  });
}
