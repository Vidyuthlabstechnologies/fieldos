/// Procurement flow: Suppliers -> RFQ (purchase requests) -> PO -> GRN.
///
/// Unlike Onsite (which treats these as static records), saving a GRN here
/// feeds the cost engine's material actuals, so budget-vs-actuals updates the
/// moment goods hit the site.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import 'package:fieldos_mobile/core/format.dart';
import 'package:fieldos_mobile/core/ui.dart';
import 'package:fieldos_mobile/features/approvals/approval_chain.dart';
import 'package:fieldos_mobile/features/approvals/approval_chain_ui.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/procurement/po_share.dart';
import 'package:fieldos_mobile/features/procurement/purchase_screens.dart';
import 'package:fieldos_mobile/features/procurement/purchase_tools.dart';
import 'package:fieldos_mobile/features/procurement/quote_compare_screen.dart';
import 'package:fieldos_mobile/features/procurement/rate_hint.dart';
import 'package:fieldos_mobile/features/procurement/supplier_statement_screen.dart';
import 'package:fieldos_mobile/features/procurement/supplier_import.dart';
import 'package:fieldos_mobile/features/procurement/stock_view.dart';
import 'package:fieldos_mobile/providers.dart';
import 'package:fieldos_mobile/sync/cloud_sync_providers.dart';
import 'package:fieldos_mobile/features/shared/photo_capture.dart';
import 'package:fieldos_mobile/features/shared/photo_viewer.dart';
import 'package:fieldos_mobile/l10n/language.dart';
import 'package:fieldos_mobile/features/import/choose_file_button.dart';
import 'package:fieldos_mobile/features/mascot/mitra.dart';

class ProcurementView extends ConsumerStatefulWidget {
  const ProcurementView({
    super.key,
    required this.projectId,
    required this.companyId,
    required this.userId,
  });
  final String projectId;
  final String companyId;
  final String userId;

  @override
  ConsumerState<ProcurementView> createState() => _ProcurementViewState();
}

class _ProcurementViewState extends ConsumerState<ProcurementView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final _engine = ref.read(cloudSyncEngineProvider);
  void Function()? _vendorsLiveCallback;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _maybeSubscribeToVendorUpdates();
  }

  /// Same pattern as ProjectDetailScreen's task subscription: if cloud sync
  /// is on, a colleague adding a vendor refreshes the Suppliers tab live.
  Future<void> _maybeSubscribeToVendorUpdates() async {
    final service = ref.read(cloudSyncServiceProvider);
    if (!service.isSignedIn) return;
    final engine = _engine;
    _vendorsLiveCallback = () {
      if (mounted) ref.invalidate(suppliersProvider(widget.companyId));
    };
    engine.onVendorsChanged = _vendorsLiveCallback;
    try {
      await engine.subscribeToCompanyVendors(widget.companyId);
    } catch (_) {
      // Periodic/manual sync still covers this data; a failed live channel
      // isn't actionable from here.
    }
  }

  @override
  void dispose() {
    // ref can't be used in dispose, so the engine read in initState is used.
    if (_vendorsLiveCallback != null && identical(_engine.onVendorsChanged, _vendorsLiveCallback)) {
      _engine.onVendorsChanged = null;
    }
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          TabBar(
            controller: _tabs,
            isScrollable: true,
            tabs: [
              Tab(text: tr('Suppliers')),
              Tab(text: tr('RFQ')),
              Tab(text: tr('PO')),
              Tab(text: tr('GRN')),
              Tab(text: tr('Stock')),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _SuppliersTab(companyId: widget.companyId),
                _RfqTab(
                  projectId: widget.projectId,
                  companyId: widget.companyId,
                  userId: widget.userId,
                ),
                _PoTab(
                  projectId: widget.projectId,
                  companyId: widget.companyId,
                  userId: widget.userId,
                ),
                _GrnTab(
                  projectId: widget.projectId,
                  companyId: widget.companyId,
                  userId: widget.userId,
                ),
                StockView(projectId: widget.projectId, userId: widget.userId),
              ],
            ),
          ),
        ],
      );
}

Widget _sectionHeader(BuildContext context, String title, VoidCallback onAdd, {VoidCallback? onPaste}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
          if (onPaste != null)
            IconButton(icon: const Icon(Icons.playlist_add), tooltip: tr('Paste a list'), onPressed: onPaste),
          IconButton(icon: const Icon(Icons.add), tooltip: tr('Add'), onPressed: onAdd),
        ],
      ),
    );

// --- Suppliers ------------------------------------------------------------

/// Every site's orders and deliveries, per supplier.
final supplierLedgerProvider = FutureProvider.autoDispose.family<Map<String, SupplierLedger>, String>((ref, companyId) async {
  final db = ref.watch(appDatabaseProvider);
  final orders = <PurchaseOrder>[];
  final receipts = <MaterialReceipt>[];
  final expenses = <SiteExpense>[];
  for (final p in await db.projectDao.forCompany(companyId)) {
    orders.addAll(await db.purchaseDao.ordersFor(p.id));
    receipts.addAll(await db.materialDao.forProject(p.id));
    expenses.addAll(await db.expenseDao.forProject(p.id));
  }
  return supplierLedgers(orders, receipts, DateTime.now(),
      suppliers: await db.supplierDao.forCompany(companyId), expenses: expenses);
});

class _SuppliersTab extends ConsumerWidget {
  const _SuppliersTab({required this.companyId});
  final String companyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suppliers = ref.watch(suppliersProvider(companyId));
    final ledgers = ref.watch(supplierLedgerProvider(companyId)).value ?? const <String, SupplierLedger>{};
    return Column(
      children: [
        _sectionHeader(context, tr('Suppliers'), () => _add(context, ref), onPaste: () => _paste(context, ref)),
        Expanded(
          child: suppliers.when(
            data: (rows) => rows.isEmpty
                ? MitraEmpty(tr('No suppliers yet.'))
                : ListView(
                    children: [
                      for (final s in rows)
                        ListTile(
                          title: Text(s.name),
                          subtitle: Text([
                            ...[s.contactPhone, s.email].where((e) => e != null && e.isNotEmpty).cast<String>(),
                            if (ledgers[s.id] case final l?) ...[
                              if (l.ordered > 0) trf('ordered {amount}', {'amount': rupees(l.ordered)}),
                              if (l.received > 0) trf('delivered {amount}', {'amount': rupees(l.received)}),
                              if (l.toCome > 0) trf('{amount} still to come', {'amount': rupees(l.toCome)}),
                              if (l.balance > 0.005) trf('you owe {amount}', {'amount': rupees(l.balance)}),
                              if (l.balance < -0.005) trf('advance {amount}', {'amount': rupees(-l.balance)}),
                            ],
                          ].join(' · ')),
                          onTap: () async {
                            await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => SupplierStatementScreen(companyId: companyId, supplierId: s.id),
                            ));
                            ref.invalidate(supplierLedgerProvider(companyId));
                          },
                          trailing: switch (ledgers[s.id]) {
                            final l? when l.lateOrders > 0 =>
                              StatusPill(trf('{n} late', {'n': l.lateOrders}), tone: PillTone.danger),
                            final l? when l.openOrders > 0 => StatusPill(trf('{n} open', {'n': l.openOrders})),
                            _ => null,
                          },
                        ),
                    ],
                  ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, st) => ErrorState(error: e, stack: st),
          ),
        ),
      ],
    );
  }

  /// Many suppliers at once, with opening balances (supplier_import.dart).
  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Add many suppliers')),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                tr('One supplier per line: name, phone, GSTIN, what you owe them today. Only the name is needed. Write "advance" after an amount they hold of yours.'),
                style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            ChooseFileButton(onText: (t) => text.text = t),
            const SizedBox(height: 8),
            TextField(
              controller: text,
              minLines: 5,
              maxLines: 12,
              decoration: const InputDecoration(
                  hintText: 'Sri Balaji Cement, 9848012345, 36ABCDE1234F1Z1, 1,25,000\nRaju Sand, 15000 advance'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Add'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final rows = parseSupplierLines(text.text);
    if (rows.isEmpty) {
      showSnack(context, tr('No supplier names found. Put one supplier on each line.'), error: true);
      return;
    }
    try {
      final r = await importSuppliers(ref.read(appDatabaseProvider), companyId, rows);
      ref.invalidate(suppliersProvider(companyId));
      ref.invalidate(supplierLedgerProvider(companyId));
      if (!context.mounted) return;
      showSnack(
          context,
          r.skipped.isEmpty
              ? trf('Added {n} suppliers.', {'n': r.added.length})
              : trf('Added {n} suppliers. {m} already on the list were left as they were.',
                  {'n': r.added.length, 'm': r.skipped.length}));
    } catch (e, st) {
      if (context.mounted) showSnack(context, friendlyError(e, st), error: true);
    }
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final email = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Add supplier')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: InputDecoration(labelText: tr('Name'))),
            TextField(controller: phone, decoration: InputDecoration(labelText: tr('Phone'))),
            TextField(controller: email, decoration: InputDecoration(labelText: tr('Email'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Save'))),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await ref.read(appDatabaseProvider).supplierDao.create(SuppliersCompanion.insert(
          id: const Uuid().v4(),
          companyId: companyId,
          name: name.text.trim(),
          contactPhone: Value(phone.text.trim()),
          email: Value(email.text.trim()),
        ));
    ref.invalidate(suppliersProvider(companyId));
  }
}

// --- RFQ ------------------------------------------------------------------

/// Quotes entered for each purchase request of a site.
final supplierQuoteCountsProvider = FutureProvider.autoDispose.family<Map<String, int>, String>((ref, projectId) async {
  final out = <String, int>{};
  for (final q in await ref.watch(appDatabaseProvider).supplierQuoteDao.forProject(projectId)) {
    out[q.requestId] = (out[q.requestId] ?? 0) + 1;
  }
  return out;
});

class _RfqTab extends ConsumerWidget {
  const _RfqTab(
      {required this.projectId, required this.companyId, required this.userId});
  final String projectId;
  final String companyId;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(requestsProvider(projectId));
    final suppliers = ref.watch(suppliersProvider(companyId));
    final quoteCounts = ref.watch(supplierQuoteCountsProvider(projectId)).value ?? const <String, int>{};
    return Column(
      children: [
        _sectionHeader(context, tr('Purchase requests (RFQ)'), () => _add(context, ref)),
        Expanded(
          child: requests.when(
            data: (rows) => rows.isEmpty
                ? MitraEmpty(tr('No RFQs yet.'))
                : ListView(
                    children: [
                      for (final r in rows) _requestTile(context, ref, r, suppliers, quoteCounts),
                    ],
                  ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, st) => ErrorState(error: e, stack: st),
          ),
        ),
      ],
    );
  }

  /// A request over the owner's approval amounts waits for its approvals
  /// before it can become a PO.
  Widget _requestTile(BuildContext context, WidgetRef ref, PurchaseRequest r, AsyncValue<List<Supplier>> suppliers,
      Map<String, int> quoteCounts) {
    final chain = r.status == 'pending'
        ? chainViewFor(ref,
            companyId: companyId,
            projectId: projectId,
            kind: ApprovalKind.purchaseRequest,
            itemId: r.id,
            amount: r.estimatedAmount ?? 0,
            createdAt: r.createdAt)
        : null;
    final waiting = chain != null && !chain.status.complete;
    return ListTile(
      key: Key('request-${r.id}'),
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => QuoteCompareScreen(requestId: r.id, companyId: companyId, userId: userId)));
        ref.invalidate(requestsProvider(projectId));
        ref.invalidate(supplierQuoteCountsProvider(projectId));
      },
      title: Text(r.materialName),
      subtitle: Text([
        '${fmtQty(r.quantity)} ${r.unit}',
        if (r.estimatedAmount != null) trf('about {amount}', {'amount': rupees(r.estimatedAmount!)}),
        waiting ? chain.status.label : _statusLabel(r.status),
        if ((quoteCounts[r.id] ?? 0) > 0)
          (quoteCounts[r.id] == 1 ? tr('1 quote') : trf('{n} quotes', {'n': quoteCounts[r.id]!})),
      ].join(' · ')),
      trailing: r.status != 'pending' || chain == null
          ? null
          : !waiting
              ? FilledButton(
                  child: Text(tr('Make PO')),
                  onPressed: () => _makePo(context, ref, r, suppliers),
                )
              : chain.signAs != null
                  ? FilledButton.tonal(
                      child: Text(tr('Approve')),
                      onPressed: () async {
                        final ok = await signApproval(context, ref,
                            projectId: projectId,
                            kind: ApprovalKind.purchaseRequest,
                            itemId: r.id,
                            what: r.materialName,
                            view: chain);
                        if (ok == false) {
                          await ref.read(appDatabaseProvider).purchaseDao.setRequestStatus(r.id, 'rejected');
                          ref.invalidate(requestsProvider(projectId));
                        }
                      },
                    )
                  : null,
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final qty = TextEditingController();
    final unit = TextEditingController();
    final est = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Raise RFQ')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: InputDecoration(labelText: tr('Material'))),
            TextField(controller: qty, decoration: InputDecoration(labelText: tr('Qty')), keyboardType: TextInputType.number),
            TextField(controller: unit, decoration: InputDecoration(labelText: tr('Unit'))),
            TextField(controller: est, decoration: InputDecoration(labelText: tr('Est. amount')), keyboardType: TextInputType.number),
            RateHint(companyId: companyId, material: name, unit: unit, qty: qty, amount: est),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Save'))),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await ref.read(appDatabaseProvider).purchaseDao.createRequest(PurchaseRequestsCompanion.insert(
          id: const Uuid().v4(),
          projectId: projectId,
          raisedBy: userId,
          materialName: name.text.trim(),
          quantity: Value(_num(qty.text) ?? 1),
          unit: Value(unit.text.trim()),
          estimatedAmount: Value(_num(est.text)),
        ));
    ref.invalidate(requestsProvider(projectId));
  }

  Future<void> _makePo(BuildContext context, WidgetRef ref, PurchaseRequest r,
      AsyncValue<List<Supplier>> suppliers) async {
    final supplierId = await _pickSupplier(context, suppliers);
    if (supplierId == null || !context.mounted) return;
    final amount = TextEditingController(text: (r.estimatedAmount ?? '').toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Create PO')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
              controller: amount, decoration: InputDecoration(labelText: tr('PO amount')), keyboardType: TextInputType.number),
          RateHint(
            companyId: companyId,
            material: null,
            unit: null,
            qty: null,
            amount: amount,
            fixedMaterial: r.materialName,
            fixedUnit: r.unit,
            fixedQty: r.quantity,
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Create'))),
        ],
      ),
    );
    if (ok != true) return;
    final db = ref.read(appDatabaseProvider);
    await db.purchaseDao.orderFromRequest(
        r.id,
        PurchaseOrdersCompanion.insert(
          id: const Uuid().v4(),
          projectId: projectId,
          supplierId: supplierId,
          raisedBy: userId,
          totalAmount: Value(_num(amount.text)),
        ));
    ref.invalidate(requestsProvider(projectId));
    ref.invalidate(ordersProvider(projectId));
  }

  Future<String?> _pickSupplier(BuildContext context, AsyncValue<List<Supplier>> suppliers) async {
    final rows = suppliers.value ?? [];
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Add a supplier first.'))));
      return null;
    }
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Pick supplier')),
        children: [
          for (final s in rows)
            SimpleDialogOption(onPressed: () => Navigator.of(ctx).pop(s.id), child: Text(s.name)),
        ],
      ),
    );
  }
}

// --- PO -------------------------------------------------------------------

class _PoTab extends ConsumerWidget {
  const _PoTab({required this.projectId, required this.companyId, required this.userId});
  final String projectId;
  final String companyId;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(ordersProvider(projectId));
    final suppliers = ref.watch(suppliersProvider(companyId));
    final requests = ref.watch(requestsProvider(projectId)).value ?? const <PurchaseRequest>[];
    final receipts = ref.watch(receiptsProvider(projectId)).value ?? const <MaterialReceipt>[];
    final now = DateTime.now();
    return Column(
      children: [
        Expanded(
          child: orders.when(
            data: (rows) => rows.isEmpty
                ? MitraEmpty(tr('No purchase orders yet.'))
                : ListView(
                    children: [
                      for (final o in rows) _orderTile(context, ref, o, suppliers, requests, receipts, now),
                    ],
                  ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, st) => ErrorState(error: e, stack: st),
          ),
        ),
      ],
    );
  }

  /// A PO over the owner's approval amounts goes to the supplier only
  /// once it is approved.
  Widget _orderTile(BuildContext context, WidgetRef ref, PurchaseOrder o, AsyncValue<List<Supplier>> suppliers,
      List<PurchaseRequest> requests, List<MaterialReceipt> receipts, DateTime now) {
    final chain = o.status == 'cancelled'
        ? null
        : chainViewFor(ref,
            companyId: companyId,
            projectId: projectId,
            kind: ApprovalKind.purchaseOrder,
            itemId: o.id,
            amount: o.totalAmount ?? 0,
            createdAt: o.createdAt);
    final waiting = chain != null && !chain.status.complete;
    return ListTile(
      title: Text(_poTitle(o, requests.where((r) => r.id == o.requestId).firstOrNull)),
      subtitle: Text([
        _supName(suppliers, o.supplierId),
        _poStage(o, poProgress(o, requests.where((r) => r.id == o.requestId).firstOrNull, receipts)),
        if (chain != null && chain.status.required.isNotEmpty) chain.status.label,
        if (poIsLate(o, now)) trf('late since {date}', {'date': fmtDate(o.deliveryDate!, short: true)}),
        if (o.status == 'acknowledged' && o.dispatchedOn != null) _onTheWay(o),
      ].join(' · ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (waiting && chain.signAs != null)
          TextButton(
            child: Text(tr('Approve')),
            onPressed: () async {
              final ok = await signApproval(context, ref,
                  projectId: projectId,
                  kind: ApprovalKind.purchaseOrder,
                  itemId: o.id,
                  what: _poTitle(o, requests.where((r) => r.id == o.requestId).firstOrNull),
                  view: chain);
              if (ok == false) {
                await ref.read(appDatabaseProvider).purchaseDao.setOrderStatus(o.id, 'cancelled');
                ref.invalidate(ordersProvider(projectId));
              }
            },
          ),
        if (!waiting)
          IconButton(
            tooltip: tr('Send to supplier'),
            icon: const Icon(Icons.share_outlined),
            onPressed: () => _sharePo(ref, o, suppliers),
          ),
        if (o.status == 'issued' || o.status == 'acknowledged')
          FilledButton(
            child: Text(tr('Receive')),
            onPressed: () => _receive(context, ref, o, requests.where((r) => r.id == o.requestId).firstOrNull,
                poProgress(o, requests.where((r) => r.id == o.requestId).firstOrNull, receipts)),
          ),
      ]),
    );
  }

  Future<void> _sharePo(WidgetRef ref, PurchaseOrder o, AsyncValue<List<Supplier>> suppliers) async {
    final requests = ref.read(requestsProvider(projectId)).value ?? const <PurchaseRequest>[];
    final projects = ref.read(projectsProvider(companyId)).value ?? const <Project>[];
    final text = poShareText(
      order: o,
      companyName: ref.read(sessionProvider).activeCompany?.name ?? '',
      projectName: projects.where((p) => p.id == projectId).firstOrNull?.name,
      supplierName: (suppliers.value ?? const <Supplier>[]).where((s) => s.id == o.supplierId).firstOrNull?.name,
      request: requests.where((r) => r.id == o.requestId).firstOrNull,
    );
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _receive(BuildContext context, WidgetRef ref, PurchaseOrder o, PurchaseRequest? request, PoProgress progress) async {
    final pending = progress.pending;
    final material = TextEditingController(text: request?.materialName ?? '');
    final qty = TextEditingController(text: pending == null || pending <= 0 ? '' : fmtQty(pending));
    final unit = TextEditingController(text: request?.unit ?? '');
    final leftToPay = o.totalAmount == null ? null : o.totalAmount! - progress.amountReceived;
    final amount = TextEditingController(text: leftToPay == null || leftToPay <= 0 ? '' : fmtQty(leftToPay));
    final photoPath = ValueNotifier<String?>(null);
    var closeOrder = true;
    void updateClose() {
      final q = _num(qty.text);
      closeOrder = pending == null || q == null || q >= pending - 0.0001;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setGrnState) => AlertDialog(
          title: Text(tr('Goods receipt (GRN)')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (progress.received > 0 && progress.ordered != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(trf('{got} of {ordered} {unit} already received', {
                    'got': fmtQty(progress.received),
                    'ordered': fmtQty(progress.ordered!),
                    'unit': progress.unit,
                  }).replaceAll('  ', ' ')),
                ),
              TextField(controller: material, decoration: InputDecoration(labelText: tr('Material (e.g. Cement)'))),
              TextField(
                controller: qty,
                decoration: InputDecoration(labelText: tr('Qty received')),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setGrnState(updateClose),
              ),
              TextField(controller: unit, decoration: InputDecoration(labelText: tr('Unit'))),
              TextField(controller: amount, decoration: InputDecoration(labelText: tr('Invoice amount')), keyboardType: TextInputType.number),
              RateHint(companyId: companyId, material: material, unit: unit, qty: qty, amount: amount),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.photo_camera),
                label: Text(photoPath.value == null ? tr('Photograph the delivery slip') : tr('Slip photo attached')),
                onPressed: () async {
                  final path = await captureCameraFirst(ctx, prefix: 'grn');
                  if (path != null) {
                    photoPath.value = path;
                    setGrnState(() {});
                  }
                },
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: closeOrder,
                onChanged: (v) => setGrnState(() => closeOrder = v ?? true),
                title: Text(tr('Everything on this order has come')),
                subtitle: closeOrder ? null : Text(tr('The order stays open for the rest.')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Receive'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final db = ref.read(appDatabaseProvider);
    await db.purchaseDao.receiveAgainstOrder(o.id, closeOrder: closeOrder, slipPath: photoPath.value, MaterialReceiptsCompanion.insert(
          id: const Uuid().v4(),
          projectId: projectId,
          poId: Value(o.id),
          supplierId: Value(o.supplierId),
          costHeadId: const Value(null),
          materialName: material.text.trim().isEmpty ? tr('Goods from PO') : material.text.trim(),
          quantity: _num(qty.text) ?? 1,
          unit: Value(unit.text.trim()),
          amount: _num(amount.text) ?? 0,
          receivedBy: userId,
          receivedOn: DateTime.now(),
        ));
    ref.invalidate(ordersProvider(projectId));
    ref.invalidate(receiptsProvider(projectId));
    ref.invalidate(receiptSlipsProvider(projectId));
    ref.invalidate(siteStockProvider(projectId));
    ref.invalidate(costSummaryProvider(projectId));
  }
}

/// A typed number, with Indian thousands commas ("1,20,000") allowed, as
/// the rate hint under the same fields already reads them.
double? _num(String s) => double.tryParse(westernDigits(s.trim().replaceAll(',', '')));

String _supName(AsyncValue<List<Supplier>> suppliers, String id) {
  for (final s in suppliers.value ?? const <Supplier>[]) {
    if (s.id == id) return s.name;
  }
  return tr('Supplier not on this phone');
}

String _poTitle(PurchaseOrder o, PurchaseRequest? request) {
  final what = request == null
      ? tr('Purchase order')
      : [request.materialName.trim(), fmtQty(request.quantity), request.unit.trim()].where((e) => e.isNotEmpty).join(' ');
  return o.totalAmount == null ? what : '$what · ${rupees(o.totalAmount!)}';
}

/// What the supplier said from their free portal when they sent it.
String _onTheWay(PurchaseOrder o) {
  final vehicle = o.dispatchVehicle?.trim() ?? '';
  final note = o.supplierNote?.trim() ?? '';
  return [
    vehicle.isEmpty
        ? trf('on the way since {date}', {'date': fmtDate(o.dispatchedOn!, short: true)})
        : trf('on the way in {vehicle} since {date}', {'vehicle': vehicle, 'date': fmtDate(o.dispatchedOn!, short: true)}),
    if (note.isNotEmpty) note,
  ].join(' · ');
}

/// "Sent to supplier", or how much of it has come when it came in parts.
String _poStage(PurchaseOrder o, PoProgress p) {
  if (p.partlyReceived && !closedOrderStatuses.contains(o.status)) {
    return trf('{got} of {ordered} received, {left} to come',
        {'got': fmtQty(p.received), 'ordered': fmtQty(p.ordered!), 'left': fmtQty(p.pending!)});
  }
  return _statusLabel(o.status);
}

/// Request and order stages in plain words.
String _statusLabel(String status) => switch (status) {
      'pending' => tr('Waiting for a PO'),
      'approved' => tr('Approved'),
      'rejected' => tr('Rejected'),
      'ordered' => tr('Ordered'),
      'issued' => tr('Sent to supplier'),
      'acknowledged' => tr('Supplier confirmed'),
      'delivered' => tr('Delivered'),
      'cancelled' => tr('Cancelled'),
      _ => status.isEmpty ? status : '${status[0].toUpperCase()}${status.substring(1).replaceAll('_', ' ')}',
    };

// --- GRN ------------------------------------------------------------------

/// The delivery slips of the site's receipts, by receipt id.
final receiptSlipsProvider = FutureProvider.autoDispose.family<Map<String, List<ReceiptAttachment>>, String>(
    (ref, projectId) => ref.watch(appDatabaseProvider).materialDao.slipsForProject(projectId));

class _GrnTab extends ConsumerWidget {
  const _GrnTab({required this.projectId, required this.companyId, required this.userId});
  final String projectId;
  final String companyId;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipts = ref.watch(receiptsProvider(projectId));
    final slips = ref.watch(receiptSlipsProvider(projectId)).value ?? const {};
    return receipts.when(
      data: (rows) => rows.isEmpty
          ? MitraEmpty(tr('No goods receipts yet.'))
          : ListView(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    child: TextButton.icon(
                      icon: const Icon(Icons.trending_up),
                      label: Text(tr('Material rates')),
                      onPressed: () => openMaterialRates(context, projectId, companyId),
                    ),
                  ),
                ),
                for (final m in rows)
                  ListTile(
                    leading: const Icon(Icons.inventory),
                    title: Text(m.materialName),
                    subtitle: Text([
                      '${fmtQty(m.quantity)} ${m.unit ?? ''}'.trim(),
                      rupees(m.amount),
                      trf('received {date}', {'date': fmtDate(m.receivedOn, short: true)}),
                    ].join(' · ')),
                    trailing: (slips[m.id] ?? const []).isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr('Delivery slip'),
                            icon: const Icon(Icons.receipt_long_outlined),
                            onPressed: () {
                              final paths = [
                                for (final a in slips[m.id]!)
                                  if (File(a.filePath).existsSync()) a.filePath,
                              ];
                              if (paths.isEmpty) {
                                showSnack(context, tr('The photo has not reached this phone yet. Sync and try again.'));
                              } else {
                                showPhotoViewer(context, paths, shareText: m.materialName);
                              }
                            },
                          ),
                  ),
              ],
            ),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, st) => ErrorState(error: e, stack: st),
    );
  }
}
