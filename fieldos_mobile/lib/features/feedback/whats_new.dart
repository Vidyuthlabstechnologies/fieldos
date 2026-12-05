/// "What's new": a short note after an update, and the same list in
/// Settings. Notes are keyed by [latestNotesId]; bump it (and add the note
/// at the top of [releaseNotes]) when a release has something worth saying.
/// Brand-new installs are marked as seen and never get the sheet.
library;

import 'package:flutter/material.dart';

import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/l10n/language.dart';

const whatsNewSeenKey = 'whats_new_seen';

class ReleaseNote {
  const ReleaseNote(this.title, this.body, [this.icon = Icons.auto_awesome_outlined]);
  final String title;
  final String body;
  final IconData icon;
}

/// Newest first. Labels are literals so the translation tables cover them.
List<ReleaseNote> releaseNotes() => [
      ReleaseNote(
        tr('Plan against actual labour'),
        tr("Owners and project managers can set the days of pay planned each week for each trade. The Labour tab then shows the week's days against the plan."),
        Icons.event_available_outlined,
      ),
      ReleaseNote(
        tr('Import from Excel'),
        tr('Pick an Excel or CSV file when you add many workers, suppliers or materials. The first row can be headings.'),
        Icons.upload_file_outlined,
      ),
      ReleaseNote(
        tr('Labour this week'),
        tr("See each trade's days of pay against the week before on the Labour tab."),
        Icons.groups_outlined,
      ),
      ReleaseNote(
        tr('A place for what is new'),
        tr('After an update, a short note like this tells you what changed. You can read it again in Settings.'),
      ),
    ];

const latestNotesId = 3;

/// True when the sheet should show: an existing user who has not seen
/// this note. A brand-new install (no company yet) is marked seen instead.
Future<bool> shouldShowWhatsNew(AppDatabase db, {required bool existingUser}) async {
  final seen = int.tryParse(await db.settingsDao.get(whatsNewSeenKey) ?? '') ?? 0;
  if (seen >= latestNotesId) return false;
  if (!existingUser) {
    await db.settingsDao.set(whatsNewSeenKey, '$latestNotesId');
    return false;
  }
  return true;
}

Future<void> showWhatsNewSheet(BuildContext context, AppDatabase db) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr("What's new"), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final n in releaseNotes())
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(n.icon),
                      title: Text(n.title),
                      subtitle: Text(n.body),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(key: const Key('whats-new-ok'), onPressed: () => Navigator.pop(ctx), child: Text(tr('Got it'))),
            ),
          ],
        ),
      ),
    ),
  );
  await db.settingsDao.set(whatsNewSeenKey, '$latestNotesId');
}

/// Wraps the home screen; shows the sheet once, after the first frame.
class WhatsNewGate extends StatefulWidget {
  const WhatsNewGate({super.key, required this.db, required this.companyId, required this.child});
  final AppDatabase db;
  final String companyId;
  final Widget child;

  @override
  State<WhatsNewGate> createState() => _WhatsNewGateState();
}

class _WhatsNewGateState extends State<WhatsNewGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final existing = (await widget.db.projectDao.forCompany(widget.companyId)).isNotEmpty;
      final show = await shouldShowWhatsNew(widget.db, existingUser: existing);
      if (show && mounted) await showWhatsNewSheet(context, widget.db);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
