/// The "rate FieldOS" dialog, shown after a daily report is sent (rules in
/// rating_rules.dart). Android only: it opens the app's own Google Play page.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:fieldos_mobile/core/market.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/feedback/rating_rules.dart';
import 'package:fieldos_mobile/l10n/language.dart';

/// Counts the report just sent and asks for a rating when it is time.
Future<void> countSentReportAndMaybeAsk(BuildContext context, AppDatabase db, {DateTime? now}) async {
  final n = (int.tryParse(await db.settingsDao.get(ratingSentKey) ?? '') ?? 0) + 1;
  await db.settingsDao.set(ratingSentKey, '$n');
  if (defaultTargetPlatform != TargetPlatform.android) return;
  final today = now ?? DateTime.now();
  final state = RatingState.parse(await db.settingsDao.get(ratingAskedKey));
  if (!shouldAskForRating(reportsSent: n, state: state, now: today)) return;
  if (!context.mounted) return;
  final rate = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Enjoying FieldOS?')),
      content: Text(tr('Your report went out. If FieldOS is saving you time, a rating on Google Play helps other builders find it.')),
      actions: [
        TextButton(key: const Key('rating-later'), onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Not now'))),
        FilledButton(key: const Key('rating-rate'), onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Rate FieldOS'))),
      ],
    ),
  );
  if (rate == null) return; // dismissed by tapping outside: ask again later without counting
  final next = RatingState(asks: state.asks + 1, lastAsk: today, done: rate);
  await db.settingsDao.set(ratingAskedKey, next.encode());
  if (rate) {
    await launchUrl(Uri.parse(playStoreLink), mode: LaunchMode.externalApplication).catchError((_) => false);
  }
}
