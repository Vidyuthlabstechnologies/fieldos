/// Worker directory per project (name, role, phone, daily wage, active/inactive).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:uuid/uuid.dart';

import 'package:fieldos_mobile/features/labour/minimum_wage.dart';
import 'package:fieldos_mobile/features/workers/worker_calendar.dart';
import 'package:fieldos_mobile/features/workers/worker_permits.dart';
import 'package:fieldos_mobile/features/workers/worker_permits_screen.dart';
import 'package:fieldos_mobile/features/workers/worker_tools.dart';
import 'package:fieldos_mobile/core/market.dart';
import 'package:fieldos_mobile/core/format.dart';
import 'package:fieldos_mobile/core/ui.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/providers.dart';
import 'package:fieldos_mobile/features/money/expense_heads.dart';
import 'package:fieldos_mobile/l10n/language.dart';
import 'package:fieldos_mobile/features/import/choose_file_button.dart';
import 'package:fieldos_mobile/features/mascot/mitra.dart';

class WorkersView extends ConsumerStatefulWidget {
  const WorkersView({
    super.key,
    required this.projectId,
    required this.userId,
  });
  final String projectId;
  final String userId;

  @override
  ConsumerState<WorkersView> createState() => _WorkersViewState();
}

class _WorkersViewState extends ConsumerState<WorkersView> {
  final _search = TextEditingController();
  String? _role;
  bool _activeOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workersList = ref.watch(workersProvider(widget.projectId));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Long words (Tamil, large text) shrink the title, never the
              // add buttons off the edge.
              Expanded(
                child: Text(tr('Workers'),
                    style: Theme.of(context).textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (permitKinds.isNotEmpty)
                  IconButton(
                    key: const Key('site-permits'),
                    icon: const Icon(Icons.badge_outlined),
                    tooltip: tr('Permits and cards'),
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => SitePermitsScreen(projectId: widget.projectId))),
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.playlist_add),
                  label: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.4),
                    child: Text(tr('Add many'), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  onPressed: () => _addMany(context),
                ),
                IconButton(icon: const Icon(Icons.add), tooltip: tr('Add worker'), onPressed: () => _addWorker(context, ref)),
              ]),
            ],
          ),
        ),
        Expanded(
          child: workersList.when(
            data: (rows) {
              if (rows.isEmpty) return MitraEmpty(tr('No workers yet.'));
              final roles = rolesOf(rows);
              final shown = filterWorkers(rows, query: _search.text, role: _role, activeOnly: _activeOnly);
              return ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (rows.length > 5) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: tr('Search by name, skill or phone'),
                          isDense: true,
                        ),
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: Row(children: [
                        FilterChip(
                          label: Text(tr('Active')),
                          selected: _activeOnly,
                          onSelected: (v) => setState(() => _activeOnly = v),
                        ),
                        for (final r in roles) ...[
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: Text(r),
                            selected: _role == r,
                            onSelected: (v) => setState(() => _role = v ? r : null),
                          ),
                        ],
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Text(
                        trf('{shown} of {all} workers', {'shown': shown.length, 'all': rows.length}),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                  for (final w in shown) _WorkerTile(worker: w, projectId: widget.projectId),
                ],
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, st) => ErrorState(error: e, stack: st),
          ),
        ),
      ],
    );
  }

  /// True when it is fine to add: no look-alike, or the person said it is
  /// someone else.
  Future<bool> _confirmNotDuplicate(BuildContext context, String name, String? phone) async {
    final existing = await ref.read(appDatabaseProvider).workerDao.forProject(widget.projectId);
    final same = findDuplicate(existing, name: name, phone: phone);
    if (same == null || !context.mounted) return true;
    final samePhone = normalizePhone(phone).length >= nationalPhoneLength && normalizePhone(phone) == normalizePhone(same.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Already on the list?')),
        content: Text(samePhone
            ? trf('{name} already has this phone number.', {'name': same.name})
            : trf('There is already a worker called {name}.', {'name': same.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Add anyway'))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _addMany(BuildContext context) async {
    final text = TextEditingController();
    var adult = !isIndia;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('Add many workers')),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('One worker per line: name, skill, phone, daily wage. Only the name is needed.'),
                    style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: 8),
                ChooseFileButton(onText: (t) => setLocal(() => text.text = t)),
                const SizedBox(height: 8),
                TextField(
                  controller: text,
                  minLines: 5,
                  maxLines: 12,
                  decoration: const InputDecoration(hintText: 'Ramesh, Mason, 9848012345, 900\nSuresh, Helper, 600'),
                ),
                if (isIndia) WorkerAgeCheck(value: adult, onChanged: (v) => setLocal(() => adult = v), many: true),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: adult ? () => Navigator.pop(ctx, true) : null, child: Text(tr('Add'))),
          ],
        ),
      ),
    );
    final parsed = parseWorkerLines(text.text);
    if (ok != true || parsed.isEmpty || !context.mounted) return;
    final db = ref.read(appDatabaseProvider);
    final existing = [...await db.workerDao.forProject(widget.projectId)];
    var added = 0;
    final skipped = <String>[];
    for (final n in parsed) {
      if (findDuplicate(existing, name: n.name, phone: n.phone) != null) {
        skipped.add(n.name);
        continue;
      }
      final w = await db.workerDao.create(WorkersCompanion.insert(
        id: const Uuid().v4(),
        projectId: widget.projectId,
        name: n.name,
        role: Value(n.role),
        phone: Value(n.phone),
        dailyWage: Value(n.dailyWage),
        status: const Value('active'),
      ));
      existing.add(w);
      added++;
    }
    ref.invalidate(workersProvider(widget.projectId));
    if (!context.mounted) return;
    showSnack(
      context,
      skipped.isEmpty
          ? trf('{n} workers added.', {'n': added})
          : trf('{n} workers added. Already on the list: {names}.', {'n': added, 'names': skipped.join(', ')}),
    );
  }

  Future<void> _addWorker(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final role = TextEditingController();
    final phone = TextEditingController();
    final dailyWage = TextEditingController();
    final showWage = await ref.read(siteFinanceProvider(widget.projectId).future);
    final minWage = await ref.read(minimumWageForProjectProvider(widget.projectId).future);
    if (!context.mounted) return;
    var adult = !isIndia;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('Add worker')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: InputDecoration(labelText: tr('Name'))),
                TextField(controller: role, decoration: InputDecoration(labelText: tr('Role'))),
                TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Phone'))),
                if (showWage)
                  TextField(
                    controller: dailyWage,
                    decoration: InputDecoration(
                      labelText: tr('Daily wage'),
                      errorText: belowMinimumWage(parseTypedNumber(dailyWage.text), minWage)
                          ? trf('Below the minimum wage of {amount} a day that you set.', {'amount': rupees(minWage!)})
                          : null,
                    ),
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setLocal(() {}),
                  ),
                if (isIndia) WorkerAgeCheck(value: adult, onChanged: (v) => setLocal(() => adult = v)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: adult ? () => Navigator.of(ctx).pop(true) : null, child: Text(tr('Save'))),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty || !context.mounted) return;
    if (!await _confirmNotDuplicate(context, name.text, phone.text)) return;
    await ref.read(appDatabaseProvider).workerDao.create(WorkersCompanion.insert(
          id: const Uuid().v4(),
          projectId: widget.projectId,
          name: name.text.trim(),
          role: Value(role.text.trim()),
          phone: Value(phone.text.trim()),
          dailyWage: Value(parseTypedNumber(dailyWage.text)),
          status: const Value('active'),
        ));
    ref.invalidate(workersProvider(widget.projectId));
  }
}

class _WorkerTile extends ConsumerWidget {
  const _WorkerTile({required this.worker, required this.projectId});
  final Worker worker;
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permits = permitKinds.isEmpty ? null : ref.watch(workerPermitsProvider(projectId)).value;
    final permitState = permits == null ? null : workerPermitStatus(permits, worker.id, DateTime.now());
    final minWage = ref.watch(minimumWageForProjectProvider(projectId)).value;
    return Card(
      child: ListTile(
        onTap: () => openWorkerCalendar(context, worker),
        title: Text(worker.name),
        subtitle: Text([
          worker.role == null ? '' : tr(worker.role!),
          worker.phone ?? '',
          worker.dailyWage != null && (ref.watch(siteFinanceProvider(projectId)).value ?? false) ? trf(market.payHourly ? '{amount} an hour' : '{amount} a day', {'amount': rupees(worker.dailyWage!)}) : '',
        ].where((e) => e.isNotEmpty).join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (belowMinimumWage(worker.dailyWage, minWage) && (ref.watch(siteFinanceProvider(projectId)).value ?? false))
              Tooltip(
                key: const Key('below-minimum-wage'),
                message: trf('Below the minimum wage of {amount} a day that you set.', {'amount': rupees(minWage!)}),
                child: Icon(Icons.warning_amber, color: toneColor(context, PillTone.warn)),
              ),
            if (permitState == PermitStatus.expired)
              Tooltip(message: tr('A permit or card has expired'),
                  child: Icon(Icons.error_outline, color: toneColor(context, PillTone.danger)))
            else if (permitState == PermitStatus.dueSoon)
              Tooltip(message: tr('A permit or card expires soon'),
                  child: Icon(Icons.schedule, color: toneColor(context, PillTone.warn))),
            _statusBadge(worker.status),
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              initialValue: worker.status,
              onSelected: (s) async {
                if (s == 'permits') {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => WorkerPermitsScreen(worker: worker)));
                  return;
                }
                await ref.read(appDatabaseProvider).workerDao.setStatus(worker.id, s);
                ref.invalidate(workersProvider(projectId));
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(value: 'active', child: Text(tr('Active'))),
                PopupMenuItem(value: 'inactive', child: Text(tr('Inactive'))),
                if (permitKinds.isNotEmpty) PopupMenuItem(value: 'permits', child: Text(tr('Permits and cards'))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(String status) =>
      status == 'active' ? const StatusPill('Active', tone: PillTone.ok) : const StatusPill('Not active');
}
/// "Every worker is 18 or older", ticked before a worker is added in the
/// India app. The Child and Adolescent Labour (Prohibition and Regulation)
/// Act, 1986 bars children (under 14) from any work and adolescents (14 to
/// 18) from hazardous work, and building and construction work is on its
/// schedule of hazardous occupations. FieldOS keeps no date of birth (more
/// personal data than the purpose needs), so the person adding the worker
/// confirms it. The privacy policy already tells companies not to record
/// anyone under 18.
/// The company's own minimum daily wage for the site's company (India), or
/// null when none is set. Read fresh each time the Workers tab opens.
final minimumWageForProjectProvider = FutureProvider.autoDispose.family<double?, String>((ref, projectId) async {
  final db = ref.read(appDatabaseProvider);
  final p = await db.projectDao.byId(projectId);
  return p == null ? null : loadMinimumDailyWage(db, p.companyId);
});

class WorkerAgeCheck extends StatelessWidget {
  const WorkerAgeCheck({super.key, required this.value, required this.onChanged, this.many = false});
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool many;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      key: const Key('worker-age-check'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: value,
      onChanged: (v) => onChanged(v ?? false),
      title: Text(many ? tr('Every worker in this list is 18 or older') : tr('This worker is 18 or older')),
      subtitle: Text(tr('The law does not allow anyone under 18 to work on a building site.')),
    );
  }
}
