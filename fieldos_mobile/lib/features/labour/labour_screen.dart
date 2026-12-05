/// Labour attendance with GPS geofencing. A punch captures coordinates and is
/// flagged `withinGeofence` when it falls inside the project's configured
/// geofence — so site supervisors can see who clocked in on-site vs off-site,
/// feeding the cost engine's labour-productivity view.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:uuid/uuid.dart';

import 'package:fieldos_mobile/core/format.dart';
import 'package:fieldos_mobile/core/geo.dart';
import 'package:fieldos_mobile/core/market.dart';
import 'package:fieldos_mobile/core/ui.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/attendance/attendance_camera.dart';
import 'package:fieldos_mobile/features/attendance/staff_attendance.dart' show geoCheck;
import 'package:fieldos_mobile/features/labour/attendance_list.dart';
import 'package:fieldos_mobile/features/labour/day_register.dart';
import 'package:fieldos_mobile/features/labour/labour_trend.dart';
import 'package:fieldos_mobile/features/labour/day_register_screen.dart';
import 'package:fieldos_mobile/features/labour/wage_sheet_screen.dart';
import 'package:fieldos_mobile/providers.dart';
import 'package:fieldos_mobile/services/location_service.dart';
import 'package:fieldos_mobile/features/workers/worker_permits.dart';
import 'package:fieldos_mobile/features/money/expense_heads.dart';
import 'package:fieldos_mobile/l10n/language.dart';

export 'package:fieldos_mobile/core/geo.dart' show haversineMeters;

class LabourView extends ConsumerStatefulWidget {
  const LabourView(
      {super.key, required this.projectId, required this.companyId, required this.userId});
  final String projectId;
  final String companyId;
  final String userId;

  @override
  ConsumerState<LabourView> createState() => _LabourViewState();
}

class _LabourViewState extends ConsumerState<LabourView> {
  @override
  Widget build(BuildContext context) {
    final attendance = ref.watch(attendanceProvider(widget.projectId));
    final geofence = ref.watch(geofenceProvider(widget.projectId));

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _GeofenceCard(projectId: widget.projectId),
        const SizedBox(height: 8),
        if (market.middayBreak?.inSeason(DateTime.now()) ?? false) ...[
          Card(
            key: const Key('midday-break'),
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: ListTile(
              leading: const Icon(Icons.wb_sunny_outlined),
              title: Text(tr('Midday break season')),
              subtitle: Text(trf('No outdoor work from {from} to {to} until {end}. Give shade, water and rest.', {
                'from': fmtTime(DateTime(2000, 1, 1, 12, 30)),
                'to': fmtTime(DateTime(2000, 1, 1, 15)),
                'end': fmtDate(market.middayBreak!.seasonEnd(DateTime.now().year), short: true),
              })),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              icon: const Icon(Icons.login),
              label: Text(tr('Punch in')),
              onPressed: () => _punchIn(context, ref, geofence),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.groups),
              label: Text(tr('Mark many')),
              onPressed: () => _punchInMany(context, ref, geofence),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('open-day-register'),
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(tr('Day register')),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => DayRegisterScreen(projectId: widget.projectId, userId: widget.userId),
                ));
                ref.invalidate(attendanceMarksProvider(widget.projectId));
              },
            ),
          ),
          const SizedBox(width: 8),
          if (ref.watch(siteFinanceProvider(widget.projectId)).value ?? false)
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.payments),
                label: Text(tr('Wage sheet')),
                onPressed: () async {
                  final project = await ref.read(appDatabaseProvider).projectDao.byId(widget.projectId);
                  if (!context.mounted) return;
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => WageSheetScreen(
                        projectId: widget.projectId, projectName: project?.name ?? 'Site', userId: widget.userId),
                  ));
                },
              ),
            ),
        ]),
        _TodayHeadcount(projectId: widget.projectId),
        LabourTrendCard(projectId: widget.projectId, showCost: ref.watch(siteFinanceProvider(widget.projectId)).value ?? false),
        const SizedBox(height: 12),
        attendance.when(
          data: (rows) => rows.isEmpty
              ? EmptyState(
                  icon: Icons.how_to_reg_outlined,
                  title: tr('No attendance yet'),
                  message: tr('Punch workers in when they reach the site. The wage sheet counts their days from this.'),
                  compact: true,
                )
              : AttendanceList(
                  rows: rows,
                  onPunchOut: (a) => _punchOut(context, ref, a),
                  onSetOutTime: (a) => _setOutTime(context, ref, a),
                ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, st) => ErrorState(error: e, stack: st),
        ),
      ],
    );
  }

  Future<void> _punchIn(BuildContext context, WidgetRef ref, AsyncValue<ProjectGeofence?> geofence) async {
    final name = TextEditingController();
    final lat = TextEditingController();
    final lng = TextEditingController();
    final workers = await ref.read(workersProvider(widget.projectId).future);
    final activeWorkers = workers.where((w) => w.status == 'active').toList();
    String? selectedWorkerId;
    String? photoPath;
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(tr('Punch in')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (activeWorkers.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  decoration: InputDecoration(labelText: tr('Select worker (optional)')),
                  hint: Text(tr('— Type name manually —')),
                  initialValue: selectedWorkerId,
                  items: [
                    DropdownMenuItem<String>(value: '', child: Text(tr('— Type name manually —'))),
                    ...activeWorkers.map((w) => DropdownMenuItem<String>(value: w.id, child: Text(w.name))),
                  ],
                  onChanged: (v) {
                    setDialogState(() {
                      selectedWorkerId = v?.isEmpty == true ? null : v;
                      if (v != null && v.isNotEmpty) {
                        final worker = activeWorkers.firstWhere((w) => w.id == v);
                        name.text = worker.name;
                      }
                    });
                  },
                ),
                const SizedBox(height: 8),
              ],
              TextField(controller: name, decoration: InputDecoration(labelText: tr('Worker name'))),
              GpsFields(lat: lat, lng: lng),
              PunchPhotoButton(onTaken: (p) => photoPath = p),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Punch in'))),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty || !context.mounted) return;
    if (selectedWorkerId != null && permitKinds.isNotEmpty && !await _permitsAllowSite(context, selectedWorkerId!)) return;
    if (!context.mounted) return;
    if ((market.middayBreak?.covers(DateTime.now()) ?? false) && !await _middayAllows(context)) return;
    if (!context.mounted) return;

    final latV = double.tryParse(westernDigits(lat.text));
    final lngV = double.tryParse(westernDigits(lng.text));
    final geo = geoCheck(latV, lngV, geofence.value);
    final photoId = await _keepPhoto(photoPath, latV, lngV);

    await ref.read(appDatabaseProvider).attendanceDao.punchIn(LabourAttendanceCompanion.insert(
          id: const Uuid().v4(),
          projectId: widget.projectId,
          workerName: name.text.trim(),
          workerId: selectedWorkerId != null ? Value(selectedWorkerId!) : const Value.absent(),
          recordedBy: widget.userId,
          punchIn: DateTime.now(),
          lat: Value(latV),
          lng: Value(lngV),
          withinGeofence: Value(geo.within),
          distanceM: Value(geo.distanceM),
          photoId: Value(photoId),
        ));
    ref.invalidate(attendanceProvider(widget.projectId));
  }

  /// An expired work permit or site card (PLKS, Green Card, CSCS...) is
  /// a warning before the punch, never a block on the worker's pay: true
  /// when there is none, or the person goes ahead anyway.
  Future<bool> _permitsAllowSite(BuildContext context, String workerId) async {
    final permits = await ref.read(appDatabaseProvider).siteExecutionDao.permitsFor(widget.projectId);
    final expired = blockingExpired(permits, workerId, DateTime.now());
    if (expired.isEmpty || !context.mounted) return true;
    final what = [for (final p in expired) '${tr(permitKind(p.kind)!.label)} (${fmtDate(p.expiresOn)})'].join(', ');
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Expired permit')),
        content: Text(trf('{what} has expired. Working on site without it can break the law. Renew it first if you can.',
            {'what': what})),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Punch in anyway'))),
        ],
      ),
    );
    return go == true;
  }

  /// During the midday break (UAE summer), a punch-in asks first: only
  /// indoor or shaded work, or work the ministry exempts, may go on.
  Future<bool> _middayAllows(BuildContext context) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Midday break')),
        content: Text(trf(
            'Outdoor work in the sun is not allowed from {from} to {to}, 15 June to 15 September. Punch in only for indoor or shaded work, or work that is exempt, such as a concrete pour that cannot stop.',
            {'from': fmtTime(DateTime(2000, 1, 1, 12, 30)), 'to': fmtTime(DateTime(2000, 1, 1, 15))})),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Indoor or exempt work'))),
        ],
      ),
    );
    return go == true;
  }

  /// Keeps the punch photo, if one was taken; its id goes on the punches.
  Future<String?> _keepPhoto(String? path, double? lat, double? lng) async {
    if (path == null) return null;
    final row = await ref
        .read(appDatabaseProvider)
        .staffAttendanceDao
        .addPhoto(projectId: widget.projectId, filePath: path, by: widget.userId, lat: lat, lng: lng);
    return row.id;
  }

  /// Morning roll call: tick everyone who turned up and punch them all in
  /// with one GPS reading, instead of one dialog per labourer.
  Future<void> _punchInMany(BuildContext context, WidgetRef ref, AsyncValue<ProjectGeofence?> geofence) async {
    final workers = (await ref.read(workersProvider(widget.projectId).future)).where((w) => w.status == 'active').toList();
    final attendance = await ref.read(attendanceProvider(widget.projectId).future);
    // Only today's open punches: a punch-out forgotten last week must not
    // keep someone off today's roll call.
    final alreadyIn = {
      for (final a in attendance)
        if (a.punchOut == null && a.workerId != null && isSameDay(a.punchIn, DateTime.now())) a.workerId!,
    };
    final candidates = workers.where((w) => !alreadyIn.contains(w.id)).toList();
    if (!context.mounted) return;
    if (candidates.isEmpty) {
      showSnack(
          context,
          workers.isEmpty
              ? tr('Add your labourers in the Workers tab first.')
              : tr('Everyone in the Workers list is already punched in today.'));
      return;
    }
    final picked = <String>{...candidates.map((w) => w.id)};
    final lat = TextEditingController();
    final lng = TextEditingController();
    String? photoPath;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(trf('Punch in {n} of {total}', {'n': picked.length, 'total': candidates.length})),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              Row(children: [
                TextButton(onPressed: () => set(() => picked.addAll(candidates.map((w) => w.id))), child: Text(tr('All'))),
                TextButton(onPressed: () => set(picked.clear), child: Text(tr('None'))),
              ]),
              for (final w in candidates)
                CheckboxListTile(
                  dense: true,
                  value: picked.contains(w.id),
                  title: Text(w.name),
                  subtitle: w.role == null ? null : Text(w.role!),
                  onChanged: (v) => set(() => v == true ? picked.add(w.id) : picked.remove(w.id)),
                ),
              GpsFields(lat: lat, lng: lng),
              PunchPhotoButton(group: true, onTaken: (p) => photoPath = p),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Punch in'))),
          ],
        ),
      ),
    );
    if (ok != true || picked.isEmpty || !context.mounted) return;
    final latV = double.tryParse(westernDigits(lat.text));
    final lngV = double.tryParse(westernDigits(lng.text));
    final geo = geoCheck(latV, lngV, geofence.value);
    // One roll-call photo stands for everyone punched in together.
    final photoId = await _keepPhoto(photoPath, latV, lngV);
    final now = DateTime.now();
    final dao = ref.read(appDatabaseProvider).attendanceDao;
    for (final w in candidates.where((w) => picked.contains(w.id))) {
      await dao.punchIn(LabourAttendanceCompanion.insert(
        id: const Uuid().v4(),
        projectId: widget.projectId,
        workerName: w.name,
        workerId: Value(w.id),
        recordedBy: widget.userId,
        punchIn: now,
        lat: Value(latV),
        lng: Value(lngV),
        withinGeofence: Value(geo.within),
        distanceM: Value(geo.distanceM),
        photoId: Value(photoId),
      ));
    }
    ref.invalidate(attendanceProvider(widget.projectId));
  }

  /// A punch left open on an earlier day: ask when they left that day
  /// (punching out "now" would count the days in between as hours on site).
  Future<void> _setOutTime(BuildContext context, WidgetRef ref, LabourAttendanceData a) async {
    final inAt = a.punchIn.toLocal();
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 18, minute: 0),
      helpText: trf('When did {name} leave on {date}?', {'name': a.workerName, 'date': fmtDate(inAt, short: true)}),
    );
    if (picked == null || !context.mounted) return;
    final outAt = DateTime(inAt.year, inAt.month, inAt.day, picked.hour, picked.minute);
    if (!outAt.isAfter(inAt)) {
      showSnack(context, trf('Pick a time after they punched in ({time}).', {'time': fmtTime(inAt)}), error: true);
      return;
    }
    await ref.read(appDatabaseProvider).attendanceDao.punchOut(a.id, at: outAt);
    ref.invalidate(attendanceProvider(widget.projectId));
    if (context.mounted) {
      showSnack(
          context,
          trf('{name}: out at {time} on {date}',
              {'name': a.workerName, 'time': fmtTime(outAt), 'date': fmtDate(inAt, short: true)}));
    }
  }

  Future<void> _punchOut(BuildContext context, WidgetRef ref, LabourAttendanceData a) async {
    final lat = TextEditingController();
    final lng = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Punch out')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GpsFields(lat: lat, lng: lng),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Punch out'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final latV = double.tryParse(westernDigits(lat.text));
    final lngV = double.tryParse(westernDigits(lng.text));
    final g = ref.read(geofenceProvider(widget.projectId)).value;
    final within = (g != null && latV != null && lngV != null)
        ? haversineMeters(latV, lngV, g.centerLat, g.centerLng) <= g.radiusMeters
        : a.withinGeofence;
    await ref.read(appDatabaseProvider).attendanceDao.punchOut(a.id, lat: latV, lng: lngV, withinGeofence: within);
    ref.invalidate(attendanceProvider(widget.projectId));
  }
}

class _GeofenceCard extends ConsumerWidget {
  const _GeofenceCard({required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final geofence = ref.watch(geofenceProvider(projectId));
    final scheme = Theme.of(context).colorScheme;
    final set = geofence.value != null;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
        child: Row(
          children: [
            Icon(set ? Icons.gps_fixed : Icons.gps_not_fixed, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: geofence.when(
                data: (g) => Text(g == null
                    ? tr('No site area set, so punches are not checked. Set it while standing at the site.')
                    : trf('Site area: within {m} m of the point you set. Punches outside it are marked.',
                        {'m': g.radiusMeters.round()})),
                loading: () => Text(tr('Checking the site area…')),
                error: (e, st) => Text(friendlyError(e, st)),
              ),
            ),
            ConstrainedBox(
              // A long label (Tamil) wraps rather than pushing the row off a small phone.
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.36),
              child: TextButton(
                child: Text(set ? tr('Change') : tr('Set site area'), textAlign: TextAlign.center),
                onPressed: () => _configure(context, ref),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _configure(BuildContext context, WidgetRef ref) async {
    final lat = TextEditingController();
    final lng = TextEditingController();
    final radius = TextEditingController(text: '100');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Site area')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Stand in the middle of the site. Punches within the radius count as on site.')),
            GpsFields(lat: lat, lng: lng),
            TextField(
                controller: radius,
                decoration: InputDecoration(labelText: tr('Radius in metres'), helperText: tr('100 m suits most sites')),
                keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Save'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final latV = double.tryParse(westernDigits(lat.text));
    final lngV = double.tryParse(westernDigits(lng.text));
    if (latV == null || lngV == null || latV.abs() > 90 || lngV.abs() > 180) {
      showSnack(context, 'No location yet. Wait for the GPS fix, then save again.', error: true);
      return;
    }
    final r = double.tryParse(westernDigits(radius.text.trim())) ?? 100;
    if (r < 10 || r > 5000) {
      showSnack(context, 'Use a radius between 10 and 5000 metres.', error: true);
      return;
    }
    await ref.read(appDatabaseProvider).geofenceDao.set(projectId, latV, lngV, r);
    ref.invalidate(geofenceProvider(projectId));
    if (context.mounted) showSnack(context, 'Site area saved');
  }
}


/// Latitude/longitude fields filled automatically from the phone's GPS as
/// soon as the dialog opens (they used to be typed by hand, which made the
/// geofence check trivially fakeable and slow to use). Still editable, and
/// a manual value is kept if GPS is unavailable.
class GpsFields extends ConsumerStatefulWidget {
  const GpsFields({super.key, required this.lat, required this.lng});
  final TextEditingController lat;
  final TextEditingController lng;

  @override
  ConsumerState<GpsFields> createState() => _GpsFieldsState();
}

class _GpsFieldsState extends ConsumerState<GpsFields> {
  late String _status = tr('Getting your location…');
  bool _locating = true;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _status = tr('Getting your location…');
    });
    try {
      final fix = await ref.read(locationServiceProvider).currentFix();
      widget.lat.text = fix.lat.toStringAsFixed(6);
      widget.lng.text = fix.lng.toStringAsFixed(6);
      if (mounted) setState(() => _status = trf('GPS fix, accurate to about {m} m', {'m': fix.accuracyM.round()}));
    } catch (e) {
      if (mounted) setState(() => _status = e is LocationUnavailable ? e.message : tr('Could not get a GPS fix.'));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (_locating)
              const SizedBox(height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
            else
              const Icon(Icons.my_location, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text(_status, style: Theme.of(context).textTheme.bodySmall)),
            if (!_locating) TextButton(onPressed: _locate, child: Text(tr('Retry'))),
          ],
        ),
        TextField(
          controller: widget.lat,
          decoration: InputDecoration(labelText: tr('Latitude')),
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        ),
        TextField(
          controller: widget.lng,
          decoration: InputDecoration(labelText: tr('Longitude')),
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        ),
      ],
    );
  }
}

/// "Today: 14 on site · Mason 4 · Helper 8 · Carpenter 2", from punches and
/// the day register together. Hidden until someone has come.
class _TodayHeadcount extends ConsumerWidget {
  const _TodayHeadcount({required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workers = ref.watch(workersProvider(projectId)).value;
    final punches = ref.watch(attendanceProvider(projectId)).value;
    final marks = ref.watch(attendanceMarksProvider(projectId)).value;
    if (workers == null || punches == null || marks == null) return const SizedBox.shrink();
    final today = DateTime.now();
    final rows = buildRegister(workers: workers, punches: punches, marks: marks, day: today);
    final extra = unlistedPunched(workers, punches, today);
    final present = rows.where((r) => r.present).length + extra;
    if (present == 0) return const SizedBox.shrink();
    final parts = [
      for (final t in headcountByTrade(rows)) '${tr(t.trade)} ${t.people}',
      if (extra > 0) trf('{n} not in the worker list', {'n': extra}),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        key: const Key('today-headcount'),
        [trf('Today: {n} on site', {'n': present}), ...parts].join(' · '),
        style: Theme.of(context).textTheme.titleSmall,
      ),
    );
  }
}

/// "Add photo": the worker at punch-in, or the whole roll call at once.
class PunchPhotoButton extends ConsumerStatefulWidget {
  const PunchPhotoButton({super.key, required this.onTaken, this.group = false});
  final ValueChanged<String> onTaken;
  final bool group;

  @override
  ConsumerState<PunchPhotoButton> createState() => _PunchPhotoButtonState();
}

class _PunchPhotoButtonState extends ConsumerState<PunchPhotoButton> {
  String? _path;

  @override
  Widget build(BuildContext context) {
    final taken = _path != null;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: const Key('punch-photo'),
        icon: Icon(taken ? Icons.check_circle : Icons.photo_camera_outlined),
        label: Text(taken
            ? tr('Photo added')
            : widget.group
                ? tr('Add a photo of everyone')
                : tr('Add a photo')),
        onPressed: () async {
          final p = await ref.read(attendanceCameraProvider).take(selfie: false);
          if (p == null || !mounted) return;
          setState(() {
            _path = p;
          });
          widget.onTaken(p);
        },
      ),
    );
  }
}
