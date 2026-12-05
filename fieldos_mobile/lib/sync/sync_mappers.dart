/// Drift row -> Supabase (Postgres, snake_case) JSON mappers.
///
/// Deliberately explicit, one function per table, rather than reflection --
/// this is the one place a Dart camelCase/Postgres snake_case mismatch
/// would silently corrupt synced data, so every field is named out loud and
/// checked against supabase/migrations/20260823000000_initial_schema.sql by
/// hand, not inferred.
///
/// Project, Task, DprEntry, Issue, Worker, Equipment, Inspection,
/// Subcontractor, WorkOrder, Approval, Supplier (-> `vendors`), the
/// estimation tree (Estimation -> CostHead -> Measurement/SteelEntry), and
/// the procurement core (PurchaseRequest -> `purchase_requisitions`,
/// PurchaseOrder -> `purchase_orders`, including status changes) are
/// covered -- chosen because their Drift columns correspond 1:1 with the
/// Postgres schema. The mobile procurement tables were deliberately brought
/// into alignment first (status vocabularies now use the remote CHECK
/// values; see tables.dart) rather than mapped while divergent. Not every
/// mobile table does correspond:
///  - MaterialReceipts has no honest mapping to either synced-shape table:
///    desktop's material_entries is a simple consumption log, and Postgres's
///    own `grns` requires a purchase_order_id (mobile allows ad-hoc receipts
///    with no PO), splits ordered_qty/received_qty where mobile stores one
///    quantity plus an amount, and has no home for cost_head_id -- which is
///    what feeds mobile's cost-engine actuals.
///  - rfqs and quotes have no mobile tables at all. A PO's quote_id is
///    preserved as an opaque uuid column so remote-created linkage isn't
///    dropped on pull, but creating/quoting RFQs from mobile means building
///    those features, not mapping existing ones.
///  - LabourAttendance is a punch-in/punch-out GPS-geofence event log;
///    Postgres's `attendance` is a daily present/absent/half_day summary
///    keyed by (worker_id, date). These aren't the same shape at all --
///    syncing would need a real punches-to-daily-summary aggregation, not
///    a column mapping.
/// Forcing any of the above would silently corrupt or mislead, so they're
/// deliberately NOT wired to those tables. Since schema v7 the phone's own
/// shapes sync instead, to phone-shaped cloud tables (site_attendance,
/// site_material_receipts, plus site_expenses, site_material_usage and
/// site_payments_received): see the section at the end of this file.
/// EquipmentLogs and InspectionItems (child rows of Equipment/Inspection)
/// sync too, checked column by column against the initial schema
/// (equipment_logs.log_type and inspection_items.status use the same
/// vocabularies as the phone). Extending to the rest of the ~30 tables is
/// a follow-up, same pattern, per-table -- verify the shapes actually
/// correspond before wiring, the way this file's docstring itself
/// demonstrates by omission.
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:fieldos_mobile/data/app_database.dart';

String? _dateOnly(DateTime? d) => d?.toIso8601String().split('T').first;
// Always UTC with its 'Z': Drift reads DateTimes back as local time, and
// an ISO string with no offset is taken as UTC by Postgres (timestamptz),
// which put an IST phone's resolved/decided/approved times 5:30 off.
String? _timestamp(DateTime? d) => d?.toUtc().toIso8601String();

Map<String, dynamic> projectToSupabaseJson(Project p) => {
      'id': p.id,
      'company_id': p.companyId,
      'name': p.name,
      'client_name': p.clientName,
      'location_lat': p.locationLat,
      'location_lng': p.locationLng,
      'geofence_radius_m': p.geofenceRadiusM,
      'site_state': p.siteState,
      'start_date': _dateOnly(p.startDate),
      'end_date': _dateOnly(p.endDate),
      'status': p.status,
    };

Map<String, dynamic> taskToSupabaseJson(Task t) => {
      'id': t.id,
      'project_id': t.projectId,
      'title': t.title,
      'assignee_id': t.assigneeId,
      'due_date': _dateOnly(t.dueDate),
      'status': t.status,
      'progress': t.progress,
      'priority': t.priority,
      'start_date': _dateOnly(t.startDate),
      'verify_required': t.verifyRequired,
    };

Map<String, dynamic> dprEntryToSupabaseJson(DprEntry d) => {
      'id': d.id,
      'project_id': d.projectId,
      'created_by': d.createdBy,
      'entry_date': _dateOnly(d.entryDate),
      'work_summary': d.workSummary,
      'manpower_count': d.manpowerCount,
      'weather': d.weather,
      'status': d.status,
      'source': d.source,
    };

Map<String, dynamic> issueToSupabaseJson(Issue i) => {
      'id': i.id,
      'project_id': i.projectId,
      'dpr_entry_id': i.dprEntryId,
      'description': i.description,
      'severity': i.severity,
      'status': i.status,
      'resolved_at': _timestamp(i.resolvedAt),
    };

Map<String, dynamic> workerToSupabaseJson(Worker w) => {
      'id': w.id,
      'project_id': w.projectId,
      'name': w.name,
      'role': w.role,
      'phone': w.phone,
      'daily_wage': w.dailyWage,
      'status': w.status,
    };

Map<String, dynamic> equipmentToSupabaseJson(EquipmentData e) => {
      'id': e.id,
      'project_id': e.projectId,
      'name': e.name,
      'equipment_type': e.equipmentType,
      'model': e.model,
      'registration_number': e.registrationNumber,
      'status': e.status,
      'daily_rate': e.dailyRate,
      'notes': e.notes,
      // v12 hire columns go only when used, like the money book's.
      if (e.hourlyRate != null || e.ownership != 'own') ...{
        'hourly_rate': e.hourlyRate,
        'ownership': e.ownership,
        'hired_from': e.hiredFrom,
        'hired_on': _isoDate(e.hiredOn),
        'return_due_on': _isoDate(e.returnDueOn),
        'returned_on': _isoDate(e.returnedOn),
      },
    };

String? _isoDate(DateTime? d) => d == null
    ? null
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _readDate(Object? v) {
  final d = v == null ? null : DateTime.tryParse(v as String);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

Map<String, dynamic> inspectionToSupabaseJson(Inspection i) => {
      'id': i.id,
      'project_id': i.projectId,
      'title': i.title,
      'inspection_type': i.inspectionType,
      'status': i.status,
      'inspector_id': i.inspectorId,
      'scheduled_date': _dateOnly(i.scheduledDate),
      'completed_date': _dateOnly(i.completedDate),
      'overall_result': i.overallResult,
      'notes': i.notes,
    };

Map<String, dynamic> equipmentLogToSupabaseJson(EquipmentLog l) => {
      'id': l.id,
      'equipment_id': l.equipmentId,
      'log_date': _dateOnly(l.logDate),
      'log_type': l.logType,
      'hours_used': l.hoursUsed,
      'description': l.description,
      'cost': l.cost,
      'created_by': l.createdBy,
    };

Map<String, dynamic> inspectionItemToSupabaseJson(InspectionItem i) => {
      'id': i.id,
      'inspection_id': i.inspectionId,
      'item_description': i.itemDescription,
      'status': i.status,
      'notes': i.notes,
      'sort_order': i.sortOrder,
    };

Map<String, dynamic> subcontractorToSupabaseJson(Subcontractor s) => {
      'id': s.id,
      'company_id': s.companyId,
      'name': s.name,
      'contact_phone': s.contactPhone,
      'trade': s.trade,
    };

Map<String, dynamic> workOrderToSupabaseJson(WorkOrder w) => {
      'id': w.id,
      'project_id': w.projectId,
      'subcontractor_id': w.subcontractorId,
      'description': w.description,
      'agreed_amount': w.agreedAmount,
      'billed_amount': w.billedAmount,
      'status': w.status,
      // v16 columns go only when set, so a work order without them still
      // syncs to a cloud that doesn't have 20261110100000 yet.
      if (w.unit != null) 'unit': w.unit,
      if (w.contractQty != null) 'contract_qty': w.contractQty,
      if (w.rate != null) 'rate': w.rate,
      if (w.costCodeId != null) 'cost_code_id': w.costCodeId,
    };

Map<String, dynamic> approvalToSupabaseJson(Approval a) => {
      'id': a.id,
      'project_id': a.projectId,
      'entity_type': a.entityType,
      'entity_id': a.entityId,
      'requested_by': a.requestedBy,
      'status': a.status,
      'approver_id': a.approverId,
      'decision_note': a.decisionNote,
      'decided_at': _timestamp(a.decidedAt),
    };

Map<String, dynamic> supplierToSupabaseJson(Supplier s) => {
      'id': s.id,
      'company_id': s.companyId,
      'name': s.name,
      'contact_person': s.contactPerson,
      'phone': s.contactPhone,
      'email': s.email,
      'address': s.address,
      'gst_number': s.gstNumber,
      'category': s.category,
      'notes': s.notes,
      if (s.openingBalance != null) 'opening_balance': s.openingBalance,
    };

Map<String, dynamic> estimationToSupabaseJson(Estimation e) => {
      'id': e.id,
      'project_id': e.projectId,
      'name': e.name,
      'status': e.status,
      'contractor_profit_percent': e.contractorProfitPercent,
      'created_by': e.createdBy,
    };

Map<String, dynamic> costHeadToSupabaseJson(CostHead c) => {
      'id': c.id,
      'estimation_id': c.estimationId,
      'name': c.name,
      'calculation_type': c.calculationType,
      'raw_unit': c.rawUnit,
      'billing_unit': c.billingUnit,
      'conversion_factor': c.conversionFactor,
      'rate_per_unit': c.ratePerUnit,
      'sort_order': c.sortOrder,
    };

Map<String, dynamic> measurementEntryToSupabaseJson(MeasurementEntry m) => {
      'id': m.id,
      'cost_head_id': m.costHeadId,
      'description': m.description,
      'length': m.length,
      'width': m.width,
      'depth': m.depth,
      'nos': m.nos,
      'is_deduction': m.isDeduction,
    };

Map<String, dynamic> steelEntryToSupabaseJson(SteelEntry s) => {
      'id': s.id,
      'cost_head_id': s.costHeadId,
      'description': s.description,
      'bar_dia_mm': s.barDiaMm,
      'nos': s.nos,
      'length_ft': s.lengthFt,
    };

Map<String, dynamic> purchaseRequestToSupabaseJson(PurchaseRequest r) => {
      'id': r.id,
      'project_id': r.projectId,
      'item_name': r.materialName,
      'quantity': r.quantity,
      'unit': r.unit,
      'estimated_cost': r.estimatedAmount,
      'urgency': r.urgency,
      'status': r.status,
      'requested_by': r.raisedBy,
      'approved_by': r.approvedBy,
      'approved_at': _timestamp(r.approvedAt),
      'notes': r.notes,
    };

Map<String, dynamic> purchaseOrderToSupabaseJson(PurchaseOrder o) => {
      'id': o.id,
      'project_id': o.projectId,
      'vendor_id': o.supplierId,
      'quote_id': o.quoteId,
      'requisition_id': o.requestId,
      'po_number': o.poNumber,
      'total_amount': o.totalAmount,
      'delivery_date': _dateOnly(o.deliveryDate),
      'status': o.status,
      'notes': o.notes,
      'created_by': o.raisedBy,
      if (o.costCodeId != null) 'cost_code_id': o.costCodeId,
    };

/// Documents sync the file itself through Supabase Storage (bucket
/// 'documents', object path = {projectId}/{documentId}); Postgres stores
/// only metadata with `file_path` holding that storage-relative path. The
/// row's local on-device path travels in the outbox payload under a
/// `_local_file_path` key, which SyncEngine strips before inserting --
/// it must never reach Postgres.
Map<String, dynamic> documentToSupabaseJson(Document d) => {
      'id': d.id,
      'project_id': d.projectId,
      'name': d.name,
      'category': d.category,
      'version': d.version,
      'file_path': '${d.projectId}/${d.id}',
      'file_size': d.fileSize,
      'mime_type': d.mimeType,
      'notes': d.notes,
      'uploaded_by': d.uploadedBy,
    };

/// [localPath] is where SyncEngine just downloaded the storage object on
/// this device; the local row points there instead of at another phone's
/// filesystem.
DocumentsCompanion documentFromSupabaseJson(Map<String, dynamic> row, {required String localPath}) =>
    DocumentsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      name: row['name'] as String,
      category: Value(row['category'] as String? ?? 'other'),
      version: Value(row['version'] as int? ?? 1),
      filePath: localPath,
      fileSize: Value(row['file_size'] as int?),
      mimeType: Value(row['mime_type'] as String?),
      notes: Value(row['notes'] as String?),
      uploadedBy: row['uploaded_by'] as String,
    );

// --- Reverse direction: a row pulled from Supabase (Realtime or a fetch),
// as a Postgres-shaped JSON map, into a Drift companion for upserting
// locally. Used by the pull side of the sync engine.

ProjectsCompanion projectFromSupabaseJson(Map<String, dynamic> row) => ProjectsCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      name: row['name'] as String,
      clientName: Value(row['client_name'] as String?),
      locationLat: Value((row['location_lat'] as num?)?.toDouble()),
      locationLng: Value((row['location_lng'] as num?)?.toDouble()),
      geofenceRadiusM: Value(row['geofence_radius_m'] as int?),
      siteState: Value(row['site_state'] as String?),
      startDate: Value(row['start_date'] == null ? null : DateTime.parse(row['start_date'] as String)),
      endDate: Value(row['end_date'] == null ? null : DateTime.parse(row['end_date'] as String)),
      status: Value(row['status'] as String? ?? 'planning'),
    );

TasksCompanion taskFromSupabaseJson(Map<String, dynamic> row) => TasksCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      title: row['title'] as String,
      assigneeId: Value(row['assignee_id'] as String?),
      dueDate: Value(row['due_date'] == null ? null : DateTime.parse(row['due_date'] as String)),
      status: Value(row['status'] as String? ?? 'todo'),
      progress: Value((row['progress'] as num?)?.toInt() ?? 0),
      priority: Value(row['priority'] as String? ?? 'normal'),
      startDate: Value(row['start_date'] == null ? null : DateTime.parse(row['start_date'] as String)),
      verifyRequired: Value(row['verify_required'] as bool? ?? false),
    );

DprEntriesCompanion dprEntryFromSupabaseJson(Map<String, dynamic> row) => DprEntriesCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      createdBy: row['created_by'] as String,
      entryDate: DateTime.parse(row['entry_date'] as String),
      workSummary: row['work_summary'] as String,
      manpowerCount: Value(row['manpower_count'] as int? ?? 0),
      weather: Value(row['weather'] as String?),
      status: Value(row['status'] as String? ?? 'confirmed'),
      source: Value(row['source'] as String? ?? 'manual'),
    );

IssuesCompanion issueFromSupabaseJson(Map<String, dynamic> row) => IssuesCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      dprEntryId: Value(row['dpr_entry_id'] as String?),
      description: row['description'] as String,
      severity: Value(row['severity'] as String? ?? 'medium'),
      status: Value(row['status'] as String? ?? 'open'),
      resolvedAt: Value(row['resolved_at'] == null ? null : DateTime.parse(row['resolved_at'] as String)),
    );

WorkersCompanion workerFromSupabaseJson(Map<String, dynamic> row) => WorkersCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      name: row['name'] as String,
      role: Value(row['role'] as String?),
      phone: Value(row['phone'] as String?),
      dailyWage: Value((row['daily_wage'] as num?)?.toDouble()),
      status: Value(row['status'] as String? ?? 'active'),
    );

EquipmentCompanion equipmentFromSupabaseJson(Map<String, dynamic> row) => EquipmentCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      name: row['name'] as String,
      equipmentType: Value(row['equipment_type'] as String?),
      model: Value(row['model'] as String?),
      registrationNumber: Value(row['registration_number'] as String?),
      status: Value(row['status'] as String? ?? 'available'),
      dailyRate: Value((row['daily_rate'] as num?)?.toDouble()),
      notes: Value(row['notes'] as String?),
      hourlyRate: _ifSent(row, 'hourly_rate', (v) => (v as num?)?.toDouble()),
      ownership: _ifSent(row, 'ownership', (v) => v as String? ?? 'own'),
      hiredFrom: _ifSent(row, 'hired_from', (v) => v as String?),
      hiredOn: _ifSent(row, 'hired_on', _readDate),
      returnDueOn: _ifSent(row, 'return_due_on', _readDate),
      returnedOn: _ifSent(row, 'returned_on', _readDate),
    );

InspectionsCompanion inspectionFromSupabaseJson(Map<String, dynamic> row) => InspectionsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      title: row['title'] as String,
      inspectionType: row['inspection_type'] as String,
      status: Value(row['status'] as String? ?? 'open'),
      inspectorId: Value(row['inspector_id'] as String?),
      scheduledDate: Value(row['scheduled_date'] == null ? null : DateTime.parse(row['scheduled_date'] as String)),
      completedDate: Value(row['completed_date'] == null ? null : DateTime.parse(row['completed_date'] as String)),
      overallResult: Value(row['overall_result'] as String?),
      notes: Value(row['notes'] as String?),
    );

EquipmentLogsCompanion equipmentLogFromSupabaseJson(Map<String, dynamic> row) => EquipmentLogsCompanion.insert(
      id: row['id'] as String,
      equipmentId: row['equipment_id'] as String,
      logDate: DateTime.parse(row['log_date'] as String),
      logType: row['log_type'] as String,
      hoursUsed: Value((row['hours_used'] as num?)?.toDouble()),
      description: Value(row['description'] as String?),
      cost: Value((row['cost'] as num?)?.toDouble()),
      createdBy: row['created_by'] as String,
      createdAt: row['created_at'] == null ? const Value.absent() : Value(DateTime.parse(row['created_at'] as String)),
    );

InspectionItemsCompanion inspectionItemFromSupabaseJson(Map<String, dynamic> row) => InspectionItemsCompanion.insert(
      id: row['id'] as String,
      inspectionId: row['inspection_id'] as String,
      itemDescription: row['item_description'] as String,
      status: Value(row['status'] as String? ?? 'pending'),
      notes: Value(row['notes'] as String?),
      sortOrder: Value((row['sort_order'] as num?)?.toInt() ?? 0),
    );

SubcontractorsCompanion subcontractorFromSupabaseJson(Map<String, dynamic> row) => SubcontractorsCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      name: row['name'] as String,
      contactPhone: Value(row['contact_phone'] as String?),
      trade: Value(row['trade'] as String?),
    );

WorkOrdersCompanion workOrderFromSupabaseJson(Map<String, dynamic> row) => WorkOrdersCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      subcontractorId: row['subcontractor_id'] as String,
      description: row['description'] as String,
      agreedAmount: Value((row['agreed_amount'] as num?)?.toDouble()),
      billedAmount: Value((row['billed_amount'] as num?)?.toDouble() ?? 0),
      status: Value(row['status'] as String? ?? 'active'),
      unit: _ifSent(row, 'unit', (v) => v as String?),
      contractQty: _ifSent(row, 'contract_qty', (v) => v == null ? null : _num(v)),
      rate: _ifSent(row, 'rate', (v) => v == null ? null : _num(v)),
      costCodeId: _ifSent(row, 'cost_code_id', (v) => v as String?),
    );

ApprovalsCompanion approvalFromSupabaseJson(Map<String, dynamic> row) => ApprovalsCompanion.insert(
      id: row['id'] as String,
      projectId: Value(row['project_id'] as String?),
      entityType: row['entity_type'] as String,
      entityId: row['entity_id'] as String,
      requestedBy: row['requested_by'] as String,
      status: Value(row['status'] as String? ?? 'pending'),
      approverId: Value(row['approver_id'] as String?),
      decisionNote: Value(row['decision_note'] as String?),
      decidedAt: Value(row['decided_at'] == null ? null : DateTime.parse(row['decided_at'] as String)),
    );

SuppliersCompanion supplierFromSupabaseJson(Map<String, dynamic> row) => SuppliersCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      name: row['name'] as String,
      contactPerson: Value(row['contact_person'] as String?),
      contactPhone: Value(row['phone'] as String?),
      email: Value(row['email'] as String?),
      address: Value(row['address'] as String?),
      gstNumber: Value(row['gst_number'] as String?),
      category: Value(row['category'] as String?),
      notes: Value(row['notes'] as String?),
      openingBalance: _ifSent(row, 'opening_balance', (v) => (v as num?)?.toDouble()),
    );

EstimationsCompanion estimationFromSupabaseJson(Map<String, dynamic> row) => EstimationsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      name: row['name'] as String,
      status: Value(row['status'] as String? ?? 'draft'),
      contractorProfitPercent: Value((row['contractor_profit_percent'] as num?)?.toDouble()),
      createdBy: row['created_by'] as String,
    );

CostHeadsCompanion costHeadFromSupabaseJson(Map<String, dynamic> row) => CostHeadsCompanion.insert(
      id: row['id'] as String,
      estimationId: row['estimation_id'] as String,
      name: row['name'] as String,
      calculationType: row['calculation_type'] as String,
      rawUnit: row['raw_unit'] as String,
      billingUnit: row['billing_unit'] as String,
      conversionFactor: Value((row['conversion_factor'] as num?)?.toDouble() ?? 1),
      ratePerUnit: Value((row['rate_per_unit'] as num?)?.toDouble()),
      sortOrder: Value(row['sort_order'] as int? ?? 0),
    );

MeasurementEntriesCompanion measurementEntryFromSupabaseJson(Map<String, dynamic> row) =>
    MeasurementEntriesCompanion.insert(
      id: row['id'] as String,
      costHeadId: row['cost_head_id'] as String,
      description: row['description'] as String,
      length: Value((row['length'] as num?)?.toDouble()),
      width: Value((row['width'] as num?)?.toDouble()),
      depth: Value((row['depth'] as num?)?.toDouble()),
      nos: Value((row['nos'] as num?)?.toDouble() ?? 1),
      isDeduction: Value(row['is_deduction'] as bool? ?? false),
    );

SteelEntriesCompanion steelEntryFromSupabaseJson(Map<String, dynamic> row) => SteelEntriesCompanion.insert(
      id: row['id'] as String,
      costHeadId: row['cost_head_id'] as String,
      description: row['description'] as String,
      barDiaMm: (row['bar_dia_mm'] as num).toDouble(),
      nos: (row['nos'] as num).toDouble(),
      lengthFt: (row['length_ft'] as num).toDouble(),
    );

PurchaseRequestsCompanion purchaseRequestFromSupabaseJson(Map<String, dynamic> row) =>
    PurchaseRequestsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      raisedBy: row['requested_by'] as String,
      materialName: row['item_name'] as String,
      quantity: Value((row['quantity'] as num?)?.toDouble() ?? 1),
      unit: Value(row['unit'] as String? ?? ''),
      estimatedAmount: Value((row['estimated_cost'] as num?)?.toDouble()),
      urgency: Value(row['urgency'] as String? ?? 'normal'),
      status: Value(row['status'] as String? ?? 'pending'),
      approvedBy: Value(row['approved_by'] as String?),
      approvedAt: Value(row['approved_at'] == null ? null : DateTime.parse(row['approved_at'] as String)),
      notes: Value(row['notes'] as String?),
    );

PurchaseOrdersCompanion purchaseOrderFromSupabaseJson(Map<String, dynamic> row) =>
    PurchaseOrdersCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      supplierId: row['vendor_id'] as String,
      requestId: Value(row['requisition_id'] as String?),
      quoteId: Value(row['quote_id'] as String?),
      raisedBy: row['created_by'] as String,
      poNumber: Value(row['po_number'] as String?),
      totalAmount: Value((row['total_amount'] as num?)?.toDouble()),
      deliveryDate: Value(row['delivery_date'] == null ? null : DateTime.parse(row['delivery_date'] as String)),
      status: Value(row['status'] as String? ?? 'issued'),
      notes: Value(row['notes'] as String?),
      costCodeId: _ifSent(row, 'cost_code_id', (v) => v as String?),
      dispatchedOn: _ifSent(row, 'dispatched_on', (v) => v == null ? null : DateTime.parse(v as String)),
      dispatchVehicle: _ifSent(row, 'dispatch_vehicle', (v) => v as String?),
      supplierNote: _ifSent(row, 'supplier_note', (v) => v as String?),
    );

Map<String, dynamic> projectMessageToSupabaseJson(ProjectMessage m) => {
      'id': m.id,
      'project_id': m.projectId,
      'sender_id': m.senderId,
      'sender_name': m.senderName,
      'body': m.body,
      'created_at': _timestamp(m.createdAt.toUtc()),
    };

ProjectMessagesCompanion projectMessageFromSupabaseJson(Map<String, dynamic> row) => ProjectMessagesCompanion(
      id: Value(row['id'] as String),
      projectId: Value(row['project_id'] as String),
      senderId: Value(row['sender_id'] as String),
      senderName: Value(row['sender_name'] as String),
      body: Value(row['body'] as String),
      createdAt: Value(DateTime.parse(row['created_at'] as String)),
    );

// ---------------------------------------------------------------------------
// Site money, labour and stock (supabase/migrations/20261105050000_site_records.sql).
// These have their own phone-shaped cloud tables (site_*), so the owner sees
// the site's punches, expenses and material from anywhere without forcing
// them into the desktop app's differently-shaped attendance / grns tables
// (see the notes at the top of this file).
// ---------------------------------------------------------------------------

DateTime _parseTs(Object? v) => DateTime.parse(v as String);
DateTime? _parseTsOrNull(Object? v) => v == null ? null : DateTime.parse(v as String);
double _num(Object? v) => (v as num).toDouble();

Map<String, dynamic> attendanceToSupabaseJson(LabourAttendanceData a) => {
      'id': a.id,
      'project_id': a.projectId,
      'worker_name': a.workerName,
      'worker_id': a.workerId,
      'recorded_by': a.recordedBy,
      'punch_in': _timestamp(a.punchIn.toUtc()),
      'punch_out': _timestamp(a.punchOut?.toUtc()),
      'lat': a.lat,
      'lng': a.lng,
      'within_geofence': a.withinGeofence,
      // Only when set, so punches without them still sync to a server
      // that has not had the selfie attendance migration yet.
      if (a.photoId != null) 'photo_id': a.photoId,
      if (a.distanceM != null) 'distance_m': a.distanceM,
      if (a.accuracyM != null) 'accuracy_m': a.accuracyM,
    };

LabourAttendanceCompanion attendanceFromSupabaseJson(Map<String, dynamic> row) => LabourAttendanceCompanion(
      id: Value(row['id'] as String),
      projectId: Value(row['project_id'] as String),
      workerName: Value(row['worker_name'] as String),
      workerId: Value(row['worker_id'] as String?),
      recordedBy: Value(row['recorded_by'] as String),
      punchIn: Value(_parseTs(row['punch_in'])),
      punchOut: Value(_parseTsOrNull(row['punch_out'])),
      lat: Value((row['lat'] as num?)?.toDouble()),
      lng: Value((row['lng'] as num?)?.toDouble()),
      withinGeofence: Value(row['within_geofence'] as bool?),
      photoId: Value(row['photo_id'] as String?),
      distanceM: Value((row['distance_m'] as num?)?.toDouble()),
      accuracyM: Value((row['accuracy_m'] as num?)?.toDouble()),
    );

Map<String, dynamic> siteExpenseToSupabaseJson(SiteExpense e) => {
      'id': e.id,
      'project_id': e.projectId,
      'cost_head_id': e.costHeadId,
      'category': e.category,
      'amount': e.amount,
      'incurred_on': e.incurredOn,
      'recorded_by': e.recordedBy,
      'note': e.note,
      'worker_id': e.workerId,
      if (e.costCodeId != null) 'cost_code_id': e.costCodeId,
      // v10 money-book columns go only when set. Entries made on v10 always
      // carry a voucher number, so 20261109000000_money_book.sql must be in
      // the cloud before a v10 build ships; older rows sync either way.
      if (_usesMoneyBook(e)) ...{
        'paid_to': e.paidTo,
        'mode': e.mode,
        'gst_pct': e.gstPct,
        'gst_inter_state': e.gstInterState,
        'voucher_no': e.voucherNo,
        'voided': e.voided,
        'void_reason': e.voidReason,
        'edited_at': e.editedAt == null ? null : _timestamp(e.editedAt!.toUtc()),
        'edited_by': e.editedBy,
      },
    };

bool _usesMoneyBook(SiteExpense e) =>
    e.paidTo != null ||
    e.mode != null ||
    e.gstPct != null ||
    e.gstInterState ||
    e.voided ||
    e.editedAt != null ||
    (e.voucherNo != null && e.voucherNo! > 0);

/// A column the cloud didn't send (an older cloud schema) leaves the local
/// value alone instead of wiping it.
Value<T> _ifSent<T>(Map<String, dynamic> row, String key, T Function(Object? v) read) =>
    row.containsKey(key) ? Value(read(row[key])) : const Value.absent();

SiteExpensesCompanion siteExpenseFromSupabaseJson(Map<String, dynamic> row) => SiteExpensesCompanion(
      id: Value(row['id'] as String),
      projectId: Value(row['project_id'] as String),
      costHeadId: Value(row['cost_head_id'] as String?),
      category: Value(row['category'] as String),
      amount: Value(_num(row['amount'])),
      incurredOn: Value(row['incurred_on'] as String),
      recordedBy: Value(row['recorded_by'] as String),
      note: Value(row['note'] as String?),
      workerId: Value(row['worker_id'] as String?),
      paidTo: _ifSent(row, 'paid_to', (v) => v as String?),
      mode: _ifSent(row, 'mode', (v) => v as String?),
      gstPct: _ifSent(row, 'gst_pct', (v) => v == null ? null : _num(v)),
      gstInterState: _ifSent(row, 'gst_inter_state', (v) => v as bool? ?? false),
      // A voucher number is never taken away: a row the cloud hasn't
      // numbered yet keeps the one this phone gave it.
      voucherNo: row['voucher_no'] == null ? const Value.absent() : Value((row['voucher_no'] as num).toInt()),
      voided: _ifSent(row, 'voided', (v) => v as bool? ?? false),
      voidReason: _ifSent(row, 'void_reason', (v) => v as String?),
      editedAt: _ifSent(row, 'edited_at', (v) => v == null ? null : _parseTs(v)),
      editedBy: _ifSent(row, 'edited_by', (v) => v as String?),
      costCodeId: _ifSent(row, 'cost_code_id', (v) => v as String?),
    );

Map<String, dynamic> materialReceiptToSupabaseJson(MaterialReceipt r) => {
      'id': r.id,
      'project_id': r.projectId,
      'po_id': r.poId,
      'supplier_id': r.supplierId,
      'cost_head_id': r.costHeadId,
      'material_name': r.materialName,
      'quantity': r.quantity,
      'unit': r.unit,
      'amount': r.amount,
      'received_by': r.receivedBy,
      'received_on': _timestamp(r.receivedOn.toUtc()),
      'notes': r.notes,
    };

MaterialReceiptsCompanion materialReceiptFromSupabaseJson(Map<String, dynamic> row) => MaterialReceiptsCompanion(
      id: Value(row['id'] as String),
      projectId: Value(row['project_id'] as String),
      poId: Value(row['po_id'] as String?),
      supplierId: Value(row['supplier_id'] as String?),
      costHeadId: Value(row['cost_head_id'] as String?),
      materialName: Value(row['material_name'] as String),
      quantity: Value(_num(row['quantity'])),
      unit: Value(row['unit'] as String?),
      amount: Value(_num(row['amount'])),
      receivedBy: Value(row['received_by'] as String),
      receivedOn: Value(_parseTs(row['received_on'])),
      notes: Value(row['notes'] as String?),
    );

Map<String, dynamic> materialUsageToSupabaseJson(MaterialUsageData u) => {
      'id': u.id,
      'project_id': u.projectId,
      'material_name': u.materialName,
      'quantity': u.quantity,
      'unit': u.unit,
      'recorded_by': u.recordedBy,
      'used_on': _timestamp(u.usedOn.toUtc()),
      'note': u.note,
    };

MaterialUsageCompanion materialUsageFromSupabaseJson(Map<String, dynamic> row) => MaterialUsageCompanion(
      id: Value(row['id'] as String),
      projectId: Value(row['project_id'] as String),
      materialName: Value(row['material_name'] as String),
      quantity: Value(_num(row['quantity'])),
      unit: Value(row['unit'] as String?),
      recordedBy: Value(row['recorded_by'] as String),
      usedOn: Value(_parseTs(row['used_on'])),
      note: Value(row['note'] as String?),
    );

Map<String, dynamic> paymentReceivedToSupabaseJson(PaymentsReceivedData p) => {
      'id': p.id,
      'project_id': p.projectId,
      'amount': p.amount,
      'received_on': _timestamp(p.receivedOn.toUtc()),
      'from_party': p.fromParty,
      'mode': p.mode,
      'recorded_by': p.recordedBy,
      'note': p.note,
      if (p.voided || p.editedAt != null) ...{
        'voided': p.voided,
        'void_reason': p.voidReason,
        'edited_at': p.editedAt == null ? null : _timestamp(p.editedAt!.toUtc()),
        'edited_by': p.editedBy,
      },
    };

PaymentsReceivedCompanion paymentReceivedFromSupabaseJson(Map<String, dynamic> row) => PaymentsReceivedCompanion(
      id: Value(row['id'] as String),
      projectId: Value(row['project_id'] as String),
      amount: Value(_num(row['amount'])),
      receivedOn: Value(_parseTs(row['received_on'])),
      fromParty: Value(row['from_party'] as String),
      mode: Value(row['mode'] as String),
      recordedBy: Value(row['recorded_by'] as String),
      note: Value(row['note'] as String?),
      voided: _ifSent(row, 'voided', (v) => v as bool? ?? false),
      voidReason: _ifSent(row, 'void_reason', (v) => v as String?),
      editedAt: _ifSent(row, 'edited_at', (v) => v == null ? null : _parseTs(v)),
      editedBy: _ifSent(row, 'edited_by', (v) => v as String?),
    );

// ---------------------------------------------------------------------------
// Client bills (site_client_bills)
// ---------------------------------------------------------------------------

Map<String, dynamic> clientBillToSupabaseJson(ClientBill b) => {
      'id': b.id,
      'project_id': b.projectId,
      'kind': b.kind,
      'bill_number': b.billNumber,
      'bill_date': _dateOnly(b.billDate),
      'client_name': b.clientName,
      'client_gstin': b.clientGstin,
      // Sent only when there is one, so this build can still push bills to
      // a server that doesn't have the column yet.
      if (b.clientAddress != null) 'client_address': b.clientAddress,
      'sac': b.sac,
      'lines': b.linesJson,
      'gst_rate': b.gstRate,
      'inter_state': b.interState,
      'retention_pct': b.retentionPct,
      'tds_pct': b.tdsPct,
      'gross': b.gross,
      'net_payable': b.netPayable,
      'status': b.status,
      'notes': b.notes,
      'recorded_by': b.recordedBy,
    };

ClientBillsCompanion clientBillFromSupabaseJson(Map<String, dynamic> row) => ClientBillsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      kind: row['kind'] as String,
      billNumber: row['bill_number'] as String,
      billDate: DateTime.parse(row['bill_date'] as String),
      clientName: row['client_name'] as String,
      clientGstin: Value(row['client_gstin'] as String?),
      clientAddress: Value(row['client_address'] as String?),
      sac: Value(row['sac'] as String? ?? '995411'),
      linesJson: row['lines'] is String ? row['lines'] as String : jsonEncode(row['lines'] ?? const []),
      gstRate: Value((row['gst_rate'] as num? ?? 18).toDouble()),
      interState: Value(row['inter_state'] as bool? ?? false),
      retentionPct: Value((row['retention_pct'] as num? ?? 0).toDouble()),
      tdsPct: Value((row['tds_pct'] as num? ?? 0).toDouble()),
      gross: (row['gross'] as num).toDouble(),
      netPayable: (row['net_payable'] as num).toDouble(),
      status: Value(row['status'] as String? ?? 'issued'),
      notes: Value(row['notes'] as String?),
      recordedBy: row['recorded_by'] as String,
    );

// --- Attendance marks (app schema v11, 20261109010000_attendance_marks.sql)

Map<String, dynamic> attendanceMarkToSupabaseJson(AttendanceMark m) => {
      'id': m.id,
      'project_id': m.projectId,
      'worker_id': m.workerId,
      'day': m.day,
      'units': m.units,
      'recorded_by': m.recordedBy,
      'updated_at': _timestamp(m.updatedAt.toUtc()),
    };

AttendanceMarksCompanion attendanceMarkFromSupabaseJson(Map<String, dynamic> row) => AttendanceMarksCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      workerId: row['worker_id'] as String,
      day: row['day'] as String,
      units: Value((row['units'] as num?)?.toDouble()),
      recordedBy: row['recorded_by'] as String,
      updatedAt: row['updated_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['updated_at'] as String).toLocal()),
    );

// --- Site notes (app schema v14, 20261109040000_site_notes.sql)

Map<String, dynamic> projectNoteToSupabaseJson(ProjectNote n) => {
      'id': n.id,
      'project_id': n.projectId,
      'body': n.body,
      'pinned': n.pinned,
      'deleted': n.deleted,
      'created_by': n.createdBy,
      'created_at': _timestamp(n.createdAt.toUtc()),
      'updated_at': _timestamp(n.updatedAt.toUtc()),
    };

ProjectNotesCompanion projectNoteFromSupabaseJson(Map<String, dynamic> row) => ProjectNotesCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      body: row['body'] as String,
      pinned: Value(row['pinned'] as bool? ?? false),
      deleted: Value(row['deleted'] as bool? ?? false),
      createdBy: row['created_by'] as String,
      createdAt: row['created_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['created_at'] as String).toLocal()),
      updatedAt: row['updated_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['updated_at'] as String).toLocal()),
    );

// --- Files that ride with a row (audit P1, 2026-11-10). The row carries the
// Storage object path ({projectId}/...); the phone's own path travels under
// the transient `_local_file_path` key, which SyncEngine strips after
// uploading. See 20261110010000_attachment_sync.sql.

String _ext(String localPath) {
  final dot = localPath.lastIndexOf('.');
  final slash = localPath.lastIndexOf('/');
  if (dot <= slash || localPath.length - dot > 6) return '';
  return localPath.substring(dot).toLowerCase();
}

String dprPhotoStoragePath(String projectId, DprPhoto p) => '$projectId/dpr-photos/${p.id}${_ext(p.photoPath)}';

String expenseBillStoragePath(String projectId, ExpenseAttachment a) =>
    '$projectId/expense-bills/${a.id}${_ext(a.filePath)}';

Map<String, dynamic> dprPhotoToSupabaseJson(DprPhoto p, {required String projectId}) => {
      'id': p.id,
      'dpr_entry_id': p.dprEntryId,
      'photo_path': dprPhotoStoragePath(projectId, p),
      'caption': p.caption,
      '_local_file_path': p.photoPath,
    };

Map<String, dynamic> expenseAttachmentToSupabaseJson(ExpenseAttachment a, {required String projectId}) => {
      'id': a.id,
      'expense_id': a.expenseId,
      'file_path': expenseBillStoragePath(projectId, a),
      'mime_type': a.mimeType,
      '_local_file_path': a.filePath,
    };

/// [localPath]: where SyncEngine saved the downloaded file on this phone.
DprPhotosCompanion dprPhotoFromSupabaseJson(Map<String, dynamic> row, {required String localPath}) =>
    DprPhotosCompanion.insert(
      id: row['id'] as String,
      dprEntryId: row['dpr_entry_id'] as String,
      photoPath: localPath,
      caption: Value(row['caption'] as String?),
    );

ExpenseAttachmentsCompanion expenseAttachmentFromSupabaseJson(Map<String, dynamic> row, {required String localPath}) =>
    ExpenseAttachmentsCompanion.insert(
      id: row['id'] as String,
      expenseId: row['expense_id'] as String,
      filePath: localPath,
      mimeType: row['mime_type'] as String? ?? attachmentMimeType(localPath),
    );

// --- Weekly site close and delivery slips (app schema v15,
// 20261110030000_weekly_close.sql)

String receiptSlipStoragePath(String projectId, ReceiptAttachment a) =>
    '$projectId/receipt-slips/${a.id}${_ext(a.filePath)}';

Map<String, dynamic> receiptAttachmentToSupabaseJson(ReceiptAttachment a, {required String projectId}) => {
      'id': a.id,
      'receipt_id': a.receiptId,
      'file_path': receiptSlipStoragePath(projectId, a),
      'mime_type': a.mimeType,
      '_local_file_path': a.filePath,
    };

ReceiptAttachmentsCompanion receiptAttachmentFromSupabaseJson(Map<String, dynamic> row, {required String localPath}) =>
    ReceiptAttachmentsCompanion.insert(
      id: row['id'] as String,
      receiptId: row['receipt_id'] as String,
      filePath: localPath,
      mimeType: row['mime_type'] as String? ?? attachmentMimeType(localPath),
    );

Map<String, dynamic> closeReviewToSupabaseJson(CloseReview r) => {
      'id': r.id,
      'project_id': r.projectId,
      'week_start': r.weekStart,
      'item_kind': r.itemKind,
      'item_id': r.itemId,
      'decision': r.decision,
      'note': r.note,
      'fingerprint': r.fingerprint,
      'amount': r.amount,
      'accepted_qty': r.acceptedQty,
      'decided_by': r.decidedBy,
      'created_at': _timestamp(r.createdAt.toUtc()),
    };

CloseReviewsCompanion closeReviewFromSupabaseJson(Map<String, dynamic> row) => CloseReviewsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      weekStart: row['week_start'] as String,
      itemKind: row['item_kind'] as String,
      itemId: row['item_id'] as String,
      decision: row['decision'] as String,
      note: Value(row['note'] as String?),
      fingerprint: Value(row['fingerprint'] as String?),
      amount: Value((row['amount'] as num?)?.toDouble()),
      acceptedQty: Value((row['accepted_qty'] as num?)?.toDouble()),
      decidedBy: row['decided_by'] as String,
      createdAt: row['created_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['created_at'] as String).toLocal()),
    );

// --- v16: commercial controls ----------------------------------------------

DateTime? _localTs(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

Map<String, dynamic> costCodeToSupabaseJson(CostCode c) => {
      'id': c.id,
      'project_id': c.projectId,
      'code': c.code,
      'name': c.name,
      'original_budget': c.originalBudget,
      'uncommitted_estimate': c.uncommittedEstimate,
      'sort_order': c.sortOrder,
      'updated_at': _timestamp(c.updatedAt.toUtc()),
    };

CostCodesCompanion costCodeFromSupabaseJson(Map<String, dynamic> row) => CostCodesCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      code: row['code'] as String,
      name: row['name'] as String,
      originalBudget: Value(_num(row['original_budget'])),
      uncommittedEstimate: Value(_num(row['uncommitted_estimate'] ?? 0)),
      sortOrder: Value((row['sort_order'] as num?)?.toInt() ?? 0),
      updatedAt: row['updated_at'] == null ? const Value.absent() : Value(_localTs(row['updated_at'])!),
    );

Map<String, dynamic> workClaimToSupabaseJson(WorkClaim c) => {
      'id': c.id,
      'project_id': c.projectId,
      'work_order_id': c.workOrderId,
      'qty': c.qty,
      'location': c.location,
      'note': c.note,
      'submitted_by': c.submittedBy,
      'created_at': _timestamp(c.createdAt.toUtc()),
    };

WorkClaimsCompanion workClaimFromSupabaseJson(Map<String, dynamic> row) => WorkClaimsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      workOrderId: row['work_order_id'] as String,
      qty: _num(row['qty']),
      location: Value(row['location'] as String?),
      note: Value(row['note'] as String?),
      submittedBy: row['submitted_by'] as String,
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> workCertificationToSupabaseJson(WorkCertification c) => {
      'id': c.id,
      'project_id': c.projectId,
      'work_order_id': c.workOrderId,
      'claim_id': c.claimId,
      'accepted_qty': c.acceptedQty,
      'rejected_qty': c.rejectedQty,
      'variation_id': c.variationId,
      'note': c.note,
      'certified_by': c.certifiedBy,
      'created_at': _timestamp(c.createdAt.toUtc()),
    };

WorkCertificationsCompanion workCertificationFromSupabaseJson(Map<String, dynamic> row) =>
    WorkCertificationsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      workOrderId: row['work_order_id'] as String,
      claimId: row['claim_id'] as String,
      acceptedQty: Value(_num(row['accepted_qty'] ?? 0)),
      rejectedQty: Value(_num(row['rejected_qty'] ?? 0)),
      variationId: Value(row['variation_id'] as String?),
      note: Value(row['note'] as String?),
      certifiedBy: row['certified_by'] as String,
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> variationToSupabaseJson(Variation v) => {
      'id': v.id,
      'project_id': v.projectId,
      'work_order_id': v.workOrderId,
      'cost_code_id': v.costCodeId,
      'title': v.title,
      'origin': v.origin,
      'source_claim_id': v.sourceClaimId,
      'qty': v.qty,
      'unit': v.unit,
      'estimated_cost': v.estimatedCost,
      'schedule_days': v.scheduleDays,
      'owner_id': v.ownerId,
      'note': v.note,
      'raised_by': v.raisedBy,
      'created_at': _timestamp(v.createdAt.toUtc()),
    };

VariationsCompanion variationFromSupabaseJson(Map<String, dynamic> row) => VariationsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      workOrderId: Value(row['work_order_id'] as String?),
      costCodeId: Value(row['cost_code_id'] as String?),
      title: row['title'] as String,
      origin: row['origin'] as String,
      sourceClaimId: Value(row['source_claim_id'] as String?),
      qty: Value(row['qty'] == null ? null : _num(row['qty'])),
      unit: Value(row['unit'] as String?),
      estimatedCost: Value(_num(row['estimated_cost'] ?? 0)),
      scheduleDays: Value((row['schedule_days'] as num?)?.toInt() ?? 0),
      ownerId: Value(row['owner_id'] as String?),
      note: Value(row['note'] as String?),
      raisedBy: row['raised_by'] as String,
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> variationDecisionToSupabaseJson(VariationDecision d) => {
      'id': d.id,
      'variation_id': d.variationId,
      'project_id': d.projectId,
      'decision': d.decision,
      'approved_qty': d.approvedQty,
      'approved_cost': d.approvedCost,
      'note': d.note,
      'decided_by': d.decidedBy,
      'created_at': _timestamp(d.createdAt.toUtc()),
    };

VariationDecisionsCompanion variationDecisionFromSupabaseJson(Map<String, dynamic> row) =>
    VariationDecisionsCompanion.insert(
      id: row['id'] as String,
      variationId: row['variation_id'] as String,
      projectId: row['project_id'] as String,
      decision: row['decision'] as String,
      approvedQty: Value(row['approved_qty'] == null ? null : _num(row['approved_qty'])),
      approvedCost: Value(row['approved_cost'] == null ? null : _num(row['approved_cost'])),
      note: Value(row['note'] as String?),
      decidedBy: row['decided_by'] as String,
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

/// {projectId}/claims|certifications|variations/{id}.ext. Claim photos sit
/// under claims/ so a subcontractor's storage policy can reach them.
String commercialStoragePath(CommercialAttachment a) =>
    '${a.projectId}/${a.parentKind == 'claim' ? 'claims' : a.parentKind == 'certification' ? 'certifications' : 'variations'}/${a.id}${_ext(a.filePath)}';

Map<String, dynamic> commercialAttachmentToSupabaseJson(CommercialAttachment a) => {
      'id': a.id,
      'project_id': a.projectId,
      'parent_kind': a.parentKind,
      'parent_id': a.parentId,
      'file_path': commercialStoragePath(a),
      'mime_type': a.mimeType,
      '_local_file_path': a.filePath,
    };

CommercialAttachmentsCompanion commercialAttachmentFromSupabaseJson(Map<String, dynamic> row,
        {required String localPath}) =>
    CommercialAttachmentsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      parentKind: row['parent_kind'] as String,
      parentId: row['parent_id'] as String,
      filePath: localPath,
      mimeType: row['mime_type'] as String? ?? attachmentMimeType(localPath),
    );

Map<String, dynamic> exceptionActionToSupabaseJson(ExceptionAction a) => {
      'id': a.id,
      'project_id': a.projectId,
      'exception_key': a.exceptionKey,
      'action': a.action,
      'owner_id': a.ownerId,
      'due_on': a.dueOn,
      'note': a.note,
      'fingerprint': a.fingerprint,
      'acted_by': a.actedBy,
      'created_at': _timestamp(a.createdAt.toUtc()),
    };

ExceptionActionsCompanion exceptionActionFromSupabaseJson(Map<String, dynamic> row) => ExceptionActionsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      exceptionKey: row['exception_key'] as String,
      action: row['action'] as String,
      ownerId: Value(row['owner_id'] as String?),
      dueOn: Value(row['due_on'] as String?),
      note: Value(row['note'] as String?),
      fingerprint: Value(row['fingerprint'] as String?),
      actedBy: row['acted_by'] as String,
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

// --- Site team and access (app schema v17, 20261110210000_site_roles.sql)

Map<String, dynamic> projectMemberToSupabaseJson(ProjectMember m) => {
      'id': m.id,
      'project_id': m.projectId,
      'user_id': m.userId,
      'role': m.role,
      'approval_limit': m.approvalLimit,
    };

ProjectMembersCompanion projectMemberFromSupabaseJson(Map<String, dynamic> row) => ProjectMembersCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      userId: row['user_id'] as String,
      role: row['role'] as String,
      approvalLimit: Value((row['approval_limit'] as num?)?.toDouble()),
      createdAt: row['created_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['created_at'] as String).toLocal()),
      updatedAt: row['updated_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['updated_at'] as String).toLocal()),
    );

Map<String, dynamic> siteAccessToSupabaseJson(SiteAccessData a) => {
      'id': a.id,
      'project_id': a.projectId,
      'members_only': a.membersOnly,
    };

SiteAccessCompanion siteAccessFromSupabaseJson(Map<String, dynamic> row) => SiteAccessCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      membersOnly: Value(row['members_only'] as bool? ?? false),
    );

// --- Measurement to billing (app schema v18, 20261110310000_billing_reconciliation.sql)

Map<String, dynamic> workMeasurementToSupabaseJson(WorkMeasurement m) => {
      'id': m.id,
      'project_id': m.projectId,
      'cost_head_id': m.costHeadId,
      'description': m.description,
      'unit': m.unit,
      'rate': m.rate,
      'qty': m.qty,
      'measured_on': _dateOnly(m.measuredOn),
      'location': m.location,
      'note': m.note,
      'measured_by': m.measuredBy,
      'created_at': _timestamp(m.createdAt.toUtc()),
    };

DateTime _localDate(String s) {
  final d = DateTime.parse(s);
  return DateTime(d.year, d.month, d.day);
}

WorkMeasurementsCompanion workMeasurementFromSupabaseJson(Map<String, dynamic> r) => WorkMeasurementsCompanion.insert(
      id: r['id'] as String,
      projectId: r['project_id'] as String,
      costHeadId: Value(r['cost_head_id'] as String?),
      description: r['description'] as String,
      unit: r['unit'] as String,
      rate: Value((r['rate'] as num?)?.toDouble()),
      qty: (r['qty'] as num).toDouble(),
      measuredOn: _localDate(r['measured_on'] as String),
      location: Value(r['location'] as String?),
      note: Value(r['note'] as String?),
      measuredBy: r['measured_by'] as String,
      createdAt: r['created_at'] == null ? const Value.absent() : Value(DateTime.parse(r['created_at'] as String).toLocal()),
    );

Map<String, dynamic> measurementDecisionToSupabaseJson(WorkMeasurementDecision d) => {
      'id': d.id,
      'project_id': d.projectId,
      'measurement_id': d.measurementId,
      'decision': d.decision,
      'approved_qty': d.approvedQty,
      'note': d.note,
      'decided_by': d.decidedBy,
      'created_at': _timestamp(d.createdAt.toUtc()),
    };

WorkMeasurementDecisionsCompanion measurementDecisionFromSupabaseJson(Map<String, dynamic> r) =>
    WorkMeasurementDecisionsCompanion.insert(
      id: r['id'] as String,
      projectId: r['project_id'] as String,
      measurementId: r['measurement_id'] as String,
      decision: r['decision'] as String,
      approvedQty: Value((r['approved_qty'] as num?)?.toDouble()),
      note: Value(r['note'] as String?),
      decidedBy: r['decided_by'] as String,
      createdAt: r['created_at'] == null ? const Value.absent() : Value(DateTime.parse(r['created_at'] as String).toLocal()),
    );

Map<String, dynamic> billAllocationToSupabaseJson(BillAllocation a) => {
      'id': a.id,
      'project_id': a.projectId,
      'payment_id': a.paymentId,
      'bill_id': a.billId,
      'kind': a.kind,
      'amount': a.amount,
      'note': a.note,
      'created_by': a.createdBy,
      'created_at': _timestamp(a.createdAt.toUtc()),
    };

BillAllocationsCompanion billAllocationFromSupabaseJson(Map<String, dynamic> r) => BillAllocationsCompanion.insert(
      id: r['id'] as String,
      projectId: r['project_id'] as String,
      paymentId: r['payment_id'] as String,
      billId: r['bill_id'] as String,
      kind: Value(r['kind'] as String? ?? 'bill'),
      amount: (r['amount'] as num).toDouble(),
      note: Value(r['note'] as String?),
      createdBy: r['created_by'] as String,
      createdAt: r['created_at'] == null ? const Value.absent() : Value(DateTime.parse(r['created_at'] as String).toLocal()),
    );

Map<String, dynamic> supplierInvoiceToSupabaseJson(SupplierInvoice i) => {
      'id': i.id,
      'project_id': i.projectId,
      'supplier_id': i.supplierId,
      'po_id': i.poId,
      'invoice_number': i.invoiceNumber,
      'invoice_date': _dateOnly(i.invoiceDate),
      'amount': i.amount,
      'gst_amount': i.gstAmount,
      'qty': i.qty,
      'note': i.note,
      'voided': i.voided,
      'void_reason': i.voidReason,
      'recorded_by': i.recordedBy,
      'created_at': _timestamp(i.createdAt.toUtc()),
    };

SupplierInvoicesCompanion supplierInvoiceFromSupabaseJson(Map<String, dynamic> r) => SupplierInvoicesCompanion.insert(
      id: r['id'] as String,
      projectId: r['project_id'] as String,
      supplierId: r['supplier_id'] as String,
      poId: Value(r['po_id'] as String?),
      invoiceNumber: r['invoice_number'] as String,
      invoiceDate: _localDate(r['invoice_date'] as String),
      amount: (r['amount'] as num).toDouble(),
      gstAmount: Value((r['gst_amount'] as num? ?? 0).toDouble()),
      qty: Value((r['qty'] as num?)?.toDouble()),
      note: Value(r['note'] as String?),
      voided: Value(r['voided'] as bool? ?? false),
      voidReason: Value(r['void_reason'] as String?),
      recordedBy: r['recorded_by'] as String,
      createdAt: r['created_at'] == null ? const Value.absent() : Value(DateTime.parse(r['created_at'] as String).toLocal()),
    );

// --- v21: CRM ----------------------------------------------------------------

Map<String, dynamic> crmLeadToSupabaseJson(CrmLead l) => {
      'id': l.id,
      'company_id': l.companyId,
      'name': l.name,
      'phone': l.phone,
      'email': l.email,
      'location': l.location,
      'source': l.source,
      'work_type': l.workType,
      'estimated_value': l.estimatedValue,
      'stage': l.stage,
      'lost_reason': l.lostReason,
      'owner_id': l.ownerId,
      'created_by': l.createdBy,
      'next_follow_up': _timestamp(l.nextFollowUp?.toUtc()),
      'notes': l.notes,
      'project_id': l.projectId,
      'created_at': _timestamp(l.createdAt.toUtc()),
      'updated_at': _timestamp(l.updatedAt.toUtc()),
    };

CrmLeadsCompanion crmLeadFromSupabaseJson(Map<String, dynamic> row) => CrmLeadsCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      name: row['name'] as String,
      phone: Value(row['phone'] as String?),
      email: Value(row['email'] as String?),
      location: Value(row['location'] as String?),
      source: Value(row['source'] as String? ?? 'other'),
      workType: Value(row['work_type'] as String?),
      estimatedValue: Value((row['estimated_value'] as num?)?.toDouble()),
      stage: Value(row['stage'] as String? ?? 'new'),
      lostReason: Value(row['lost_reason'] as String?),
      ownerId: Value(row['owner_id'] as String?),
      nextFollowUp: Value(_localTs(row['next_follow_up'])),
      notes: Value(row['notes'] as String?),
      projectId: Value(row['project_id'] as String?),
      createdBy: row['created_by'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
      updatedAt: row['updated_at'] == null ? const Value.absent() : Value(_localTs(row['updated_at'])!),
    );

Map<String, dynamic> crmActivityToSupabaseJson(CrmActivity a) => {
      'id': a.id,
      'company_id': a.companyId,
      'lead_id': a.leadId,
      'kind': a.kind,
      'note': a.note,
      'by_user': a.byUser,
      'created_at': _timestamp(a.createdAt.toUtc()),
    };

CrmActivitiesCompanion crmActivityFromSupabaseJson(Map<String, dynamic> row) => CrmActivitiesCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      leadId: row['lead_id'] as String,
      kind: row['kind'] as String,
      note: row['note'] as String,
      byUser: row['by_user'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> crmQuoteToSupabaseJson(CrmQuote q) => {
      'id': q.id,
      'company_id': q.companyId,
      'lead_id': q.leadId,
      'quote_number': q.quoteNumber,
      'quote_date': _timestamp(q.quoteDate.toUtc()),
      'valid_until': _timestamp(q.validUntil?.toUtc()),
      'status': q.status,
      'lines': jsonDecode(q.linesJson),
      'gst_rate': q.gstRate,
      'inter_state': q.interState,
      'discount': q.discount,
      'total': q.total,
      'terms': q.terms,
      'created_by': q.createdBy,
      'created_at': _timestamp(q.createdAt.toUtc()),
      'updated_at': _timestamp(q.updatedAt.toUtc()),
    };

CrmQuotesCompanion crmQuoteFromSupabaseJson(Map<String, dynamic> row) => CrmQuotesCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      leadId: row['lead_id'] as String,
      quoteNumber: row['quote_number'] as String,
      quoteDate: _localTs(row['quote_date'])!,
      validUntil: Value(_localTs(row['valid_until'])),
      status: Value(row['status'] as String? ?? 'draft'),
      linesJson: Value(row['lines'] is String ? row['lines'] as String : jsonEncode(row['lines'] ?? const [])),
      gstRate: Value((row['gst_rate'] as num? ?? 18).toDouble()),
      interState: Value(row['inter_state'] as bool? ?? false),
      discount: Value((row['discount'] as num? ?? 0).toDouble()),
      total: Value((row['total'] as num? ?? 0).toDouble()),
      terms: Value(row['terms'] as String?),
      createdBy: row['created_by'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
      updatedAt: row['updated_at'] == null ? const Value.absent() : Value(_localTs(row['updated_at'])!),
    );

// --- v22: stores, stock moves, tools, staff salaries --------------------------

double? _dbl(Object? v) => (v as num?)?.toDouble();

Map<String, dynamic> storeToSupabaseJson(Store s) => {
      'id': s.id,
      'company_id': s.companyId,
      'name': s.name,
      'location': s.location,
      'archived': s.archived,
      'created_by': s.createdBy,
      'created_at': _timestamp(s.createdAt.toUtc()),
    };

StoresCompanion storeFromSupabaseJson(Map<String, dynamic> row) => StoresCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      name: row['name'] as String,
      location: Value(row['location'] as String?),
      archived: Value(row['archived'] as bool? ?? false),
      createdBy: row['created_by'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> stockMoveToSupabaseJson(StockMove m) => {
      'id': m.id,
      'company_id': m.companyId,
      'kind': m.kind,
      'from_store_id': m.fromStoreId,
      'from_project_id': m.fromProjectId,
      'to_store_id': m.toStoreId,
      'to_project_id': m.toProjectId,
      'supplier_name': m.supplierName,
      'material_name': m.materialName,
      'unit': m.unit,
      'quantity': m.quantity,
      'rate': m.rate,
      'status': m.status,
      'received_qty': m.receivedQty,
      'vehicle': m.vehicle,
      'note': m.note,
      'sent_by': m.sentBy,
      'sent_on': _timestamp(m.sentOn.toUtc()),
      'received_by': m.receivedBy,
      'received_on': _timestamp(m.receivedOn?.toUtc()),
      'created_at': _timestamp(m.createdAt.toUtc()),
    };

StockMovesCompanion stockMoveFromSupabaseJson(Map<String, dynamic> row) => StockMovesCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      kind: row['kind'] as String,
      fromStoreId: Value(row['from_store_id'] as String?),
      fromProjectId: Value(row['from_project_id'] as String?),
      toStoreId: Value(row['to_store_id'] as String?),
      toProjectId: Value(row['to_project_id'] as String?),
      supplierName: Value(row['supplier_name'] as String?),
      materialName: row['material_name'] as String,
      unit: Value(row['unit'] as String?),
      quantity: _dbl(row['quantity'])!,
      rate: Value(_dbl(row['rate'])),
      status: Value(row['status'] as String? ?? 'received'),
      receivedQty: Value(_dbl(row['received_qty'])),
      vehicle: Value(row['vehicle'] as String?),
      note: Value(row['note'] as String?),
      sentBy: row['sent_by'] as String? ?? '',
      sentOn: _localTs(row['sent_on'])!,
      receivedBy: Value(row['received_by'] as String?),
      receivedOn: Value(_localTs(row['received_on'])),
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> toolToSupabaseJson(Tool t) => {
      'id': t.id,
      'company_id': t.companyId,
      'name': t.name,
      'code': t.code,
      'category': t.category,
      'value': t.value,
      'store_id': t.storeId,
      'condition': t.condition,
      'notes': t.notes,
      'created_by': t.createdBy,
      'created_at': _timestamp(t.createdAt.toUtc()),
      'updated_at': _timestamp(t.updatedAt.toUtc()),
    };

ToolsCompanion toolFromSupabaseJson(Map<String, dynamic> row) => ToolsCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      name: row['name'] as String,
      code: Value(row['code'] as String?),
      category: Value(row['category'] as String?),
      value: Value(_dbl(row['value'])),
      storeId: Value(row['store_id'] as String?),
      condition: Value(row['condition'] as String? ?? 'in_use'),
      notes: Value(row['notes'] as String?),
      createdBy: row['created_by'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
      updatedAt: row['updated_at'] == null ? const Value.absent() : Value(_localTs(row['updated_at'])!),
    );

Map<String, dynamic> toolIssueToSupabaseJson(ToolIssue i) => {
      'id': i.id,
      'company_id': i.companyId,
      'tool_id': i.toolId,
      'project_id': i.projectId,
      'issued_to': i.issuedTo,
      'worker_id': i.workerId,
      'issued_by': i.issuedBy,
      'issued_on': _timestamp(i.issuedOn.toUtc()),
      'due_back': _timestamp(i.dueBack?.toUtc()),
      'returned_on': _timestamp(i.returnedOn?.toUtc()),
      'return_condition': i.returnCondition,
      'recover_amount': i.recoverAmount,
      'note': i.note,
      'created_at': _timestamp(i.createdAt.toUtc()),
    };

ToolIssuesCompanion toolIssueFromSupabaseJson(Map<String, dynamic> row) => ToolIssuesCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      toolId: row['tool_id'] as String,
      projectId: Value(row['project_id'] as String?),
      issuedTo: row['issued_to'] as String,
      workerId: Value(row['worker_id'] as String?),
      issuedBy: row['issued_by'] as String? ?? '',
      issuedOn: _localTs(row['issued_on'])!,
      dueBack: Value(_localTs(row['due_back'])),
      returnedOn: Value(_localTs(row['returned_on'])),
      returnCondition: Value(row['return_condition'] as String?),
      recoverAmount: Value(_dbl(row['recover_amount'])),
      note: Value(row['note'] as String?),
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> staffMemberToSupabaseJson(StaffMember s) => {
      'id': s.id,
      'company_id': s.companyId,
      'name': s.name,
      'phone': s.phone,
      'designation': s.designation,
      'project_id': s.projectId,
      'basic': s.basic,
      'hra': s.hra,
      'other_allowance': s.otherAllowance,
      'pf': s.pf,
      'esi': s.esi,
      'pt_state': s.ptState,
      'uan': s.uan,
      'joined_on': _timestamp(s.joinedOn?.toUtc()),
      'active': s.active,
      'created_at': _timestamp(s.createdAt.toUtc()),
      'updated_at': _timestamp(s.updatedAt.toUtc()),
      if (s.userId != null) 'user_id': s.userId,
    };

StaffMembersCompanion staffMemberFromSupabaseJson(Map<String, dynamic> row) => StaffMembersCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      name: row['name'] as String,
      phone: Value(row['phone'] as String?),
      designation: Value(row['designation'] as String?),
      projectId: Value(row['project_id'] as String?),
      basic: _dbl(row['basic'])!,
      hra: Value(_dbl(row['hra']) ?? 0),
      otherAllowance: Value(_dbl(row['other_allowance']) ?? 0),
      pf: Value(row['pf'] as bool? ?? true),
      esi: Value(row['esi'] as bool? ?? true),
      ptState: Value(row['pt_state'] as String? ?? 'TS'),
      uan: Value(row['uan'] as String?),
      joinedOn: Value(_localTs(row['joined_on'])),
      active: Value(row['active'] as bool? ?? true),
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
      updatedAt: row['updated_at'] == null ? const Value.absent() : Value(_localTs(row['updated_at'])!),
      userId: Value(row['user_id'] as String?),
    );

Map<String, dynamic> staffAdvanceToSupabaseJson(StaffAdvance a) => {
      'id': a.id,
      'company_id': a.companyId,
      'staff_id': a.staffId,
      'amount': a.amount,
      'given_on': _timestamp(a.givenOn.toUtc()),
      'note': a.note,
      'created_by': a.createdBy,
      'created_at': _timestamp(a.createdAt.toUtc()),
    };

StaffAdvancesCompanion staffAdvanceFromSupabaseJson(Map<String, dynamic> row) => StaffAdvancesCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      staffId: row['staff_id'] as String,
      amount: _dbl(row['amount'])!,
      givenOn: _localTs(row['given_on'])!,
      note: Value(row['note'] as String?),
      createdBy: row['created_by'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> payrollLineToSupabaseJson(PayrollLine l) => {
      'id': l.id,
      'company_id': l.companyId,
      'staff_id': l.staffId,
      'month': l.month,
      'days_in_month': l.daysInMonth,
      'paid_days': l.paidDays,
      'basic': l.basic,
      'hra': l.hra,
      'other_allowance': l.otherAllowance,
      'gross': l.gross,
      'pf_employee': l.pfEmployee,
      'esi_employee': l.esiEmployee,
      'pt': l.pt,
      'advance_recovery': l.advanceRecovery,
      'other_deduction': l.otherDeduction,
      'net': l.net,
      'pf_employer': l.pfEmployer,
      'esi_employer': l.esiEmployer,
      'status': l.status,
      'paid_on': _timestamp(l.paidOn?.toUtc()),
      'paid_mode': l.paidMode,
      'project_id': l.projectId,
      'expense_id': l.expenseId,
      'created_by': l.createdBy,
      'created_at': _timestamp(l.createdAt.toUtc()),
      'updated_at': _timestamp(l.updatedAt.toUtc()),
    };

PayrollLinesCompanion payrollLineFromSupabaseJson(Map<String, dynamic> row) => PayrollLinesCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      staffId: row['staff_id'] as String,
      month: row['month'] as String,
      daysInMonth: (row['days_in_month'] as num).toInt(),
      paidDays: _dbl(row['paid_days'])!,
      basic: _dbl(row['basic'])!,
      hra: _dbl(row['hra']) ?? 0,
      otherAllowance: _dbl(row['other_allowance']) ?? 0,
      gross: _dbl(row['gross'])!,
      pfEmployee: _dbl(row['pf_employee']) ?? 0,
      esiEmployee: _dbl(row['esi_employee']) ?? 0,
      pt: _dbl(row['pt']) ?? 0,
      advanceRecovery: _dbl(row['advance_recovery']) ?? 0,
      otherDeduction: _dbl(row['other_deduction']) ?? 0,
      net: _dbl(row['net'])!,
      pfEmployer: _dbl(row['pf_employer']) ?? 0,
      esiEmployer: _dbl(row['esi_employer']) ?? 0,
      status: Value(row['status'] as String? ?? 'draft'),
      paidOn: Value(_localTs(row['paid_on'])),
      paidMode: Value(row['paid_mode'] as String?),
      projectId: Value(row['project_id'] as String?),
      expenseId: Value(row['expense_id'] as String?),
      createdBy: row['created_by'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
      updatedAt: row['updated_at'] == null ? const Value.absent() : Value(_localTs(row['updated_at'])!),
    );

// --- v23: supplier quotes -----------------------------------------------------

Map<String, dynamic> supplierQuoteToSupabaseJson(SupplierQuote q) => {
      'id': q.id,
      'project_id': q.projectId,
      'request_id': q.requestId,
      'vendor_id': q.supplierId,
      'rate': q.rate,
      'gst_pct': q.gstPct,
      'transport': q.transport,
      'delivery_days': q.deliveryDays,
      'payment_terms': q.paymentTerms,
      'valid_until': _timestamp(q.validUntil?.toUtc()),
      'notes': q.notes,
      'status': q.status,
      'po_id': q.poId,
      'created_by': q.createdBy,
      'created_at': _timestamp(q.createdAt.toUtc()),
    };

SupplierQuotesCompanion supplierQuoteFromSupabaseJson(Map<String, dynamic> row) => SupplierQuotesCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      requestId: row['request_id'] as String,
      supplierId: row['vendor_id'] as String,
      rate: _dbl(row['rate'])!,
      gstPct: Value(_dbl(row['gst_pct']) ?? 18),
      transport: Value(_dbl(row['transport']) ?? 0),
      deliveryDays: Value((row['delivery_days'] as num?)?.toInt()),
      paymentTerms: Value(row['payment_terms'] as String?),
      validUntil: Value(_localTs(row['valid_until'])),
      notes: Value(row['notes'] as String?),
      status: Value(row['status'] as String? ?? 'received'),
      poId: Value(row['po_id'] as String?),
      createdBy: row['created_by'] as String? ?? '',
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

// --- Selfie and geofence attendance ------------------------------------------

/// {projectId}/attendance/{id}.jpg, so the site's storage policy covers it.
String attendancePhotoStoragePath(AttendancePhoto p) => '${p.projectId}/attendance/${p.id}${_ext(p.filePath)}';

Map<String, dynamic> attendancePhotoToSupabaseJson(AttendancePhoto p) => {
      'id': p.id,
      'project_id': p.projectId,
      'file_path': attendancePhotoStoragePath(p),
      'mime_type': p.mimeType,
      'taken_by': p.takenBy,
      'taken_at': _timestamp(p.takenAt.toUtc()),
      'lat': p.lat,
      'lng': p.lng,
      '_local_file_path': p.filePath,
    };

AttendancePhotosCompanion attendancePhotoFromSupabaseJson(Map<String, dynamic> row, {required String localPath}) =>
    AttendancePhotosCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      filePath: localPath,
      mimeType: Value(row['mime_type'] as String? ?? 'image/jpeg'),
      takenBy: row['taken_by'] as String,
      takenAt: _localTs(row['taken_at'])!,
      lat: Value(_dbl(row['lat'])),
      lng: Value(_dbl(row['lng'])),
    );

Map<String, dynamic> staffAttendanceToSupabaseJson(StaffAttendanceData a) => {
      'id': a.id,
      'company_id': a.companyId,
      'project_id': a.projectId,
      'user_id': a.userId,
      'day': a.day,
      'check_in': _timestamp(a.checkIn.toUtc()),
      'check_out': _timestamp(a.checkOut?.toUtc()),
      'in_lat': a.inLat,
      'in_lng': a.inLng,
      'in_accuracy_m': a.inAccuracyM,
      'in_distance_m': a.inDistanceM,
      'in_photo_id': a.inPhotoId,
      'within_geofence': a.withinGeofence,
      'out_lat': a.outLat,
      'out_lng': a.outLng,
      'out_distance_m': a.outDistanceM,
      'out_photo_id': a.outPhotoId,
      'out_within': a.outWithin,
      'status': a.status,
      'reason': a.reason,
      'reviewed_by': a.reviewedBy,
      'reviewed_at': _timestamp(a.reviewedAt?.toUtc()),
      'review_note': a.reviewNote,
      'created_at': _timestamp(a.createdAt.toUtc()),
    };

StaffAttendanceCompanion staffAttendanceFromSupabaseJson(Map<String, dynamic> row) => StaffAttendanceCompanion.insert(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      projectId: row['project_id'] as String,
      userId: row['user_id'] as String,
      day: (row['day'] as String).substring(0, 10),
      checkIn: _localTs(row['check_in'])!,
      checkOut: Value(_localTs(row['check_out'])),
      inLat: Value(_dbl(row['in_lat'])),
      inLng: Value(_dbl(row['in_lng'])),
      inAccuracyM: Value(_dbl(row['in_accuracy_m'])),
      inDistanceM: Value(_dbl(row['in_distance_m'])),
      inPhotoId: Value(row['in_photo_id'] as String?),
      withinGeofence: Value(row['within_geofence'] as bool?),
      outLat: Value(_dbl(row['out_lat'])),
      outLng: Value(_dbl(row['out_lng'])),
      outDistanceM: Value(_dbl(row['out_distance_m'])),
      outPhotoId: Value(row['out_photo_id'] as String?),
      outWithin: Value(row['out_within'] as bool?),
      status: Value(row['status'] as String? ?? 'pending'),
      reason: Value(row['reason'] as String?),
      reviewedBy: Value(row['reviewed_by'] as String?),
      reviewedAt: Value(_localTs(row['reviewed_at'])),
      reviewNote: Value(row['review_note'] as String?),
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> approvalRuleToSupabaseJson(ApprovalRule r) => {
      'id': r.id,
      'company_id': r.companyId,
      'kind': r.kind,
      'role': r.role,
      'above_amount': r.aboveAmount,
      'voided': r.voided,
      'created_by': r.createdBy,
      'created_at': _timestamp(r.createdAt.toUtc()),
    };

ApprovalRulesCompanion approvalRuleFromSupabaseJson(Map<String, dynamic> r) => ApprovalRulesCompanion.insert(
      id: r['id'] as String,
      companyId: r['company_id'] as String,
      kind: r['kind'] as String,
      role: r['role'] as String,
      aboveAmount: (r['above_amount'] as num).toDouble(),
      voided: Value(r['voided'] as bool? ?? false),
      createdBy: r['created_by'] as String,
      createdAt: r['created_at'] == null ? const Value.absent() : Value(DateTime.parse(r['created_at'] as String).toLocal()),
      updatedAt: r['updated_at'] == null ? const Value.absent() : Value(DateTime.parse(r['updated_at'] as String).toLocal()),
    );

Map<String, dynamic> approvalStepToSupabaseJson(ApprovalStep s) => {
      'id': s.id,
      'project_id': s.projectId,
      'kind': s.kind,
      'item_id': s.itemId,
      'level': s.level,
      'decision': s.decision,
      'amount': s.amount,
      'note': s.note,
      'decided_by': s.decidedBy,
      'created_at': _timestamp(s.createdAt.toUtc()),
    };

ApprovalStepsCompanion approvalStepFromSupabaseJson(Map<String, dynamic> r) => ApprovalStepsCompanion.insert(
      id: r['id'] as String,
      projectId: r['project_id'] as String,
      kind: r['kind'] as String,
      itemId: r['item_id'] as String,
      level: r['level'] as String,
      decision: r['decision'] as String,
      amount: Value((r['amount'] as num?)?.toDouble()),
      note: Value(r['note'] as String?),
      decidedBy: r['decided_by'] as String,
      createdAt: r['created_at'] == null ? const Value.absent() : Value(DateTime.parse(r['created_at'] as String).toLocal()),
    );


// --- v19: daily site close --------------------------------------------------

Map<String, dynamic> siteDayEventToSupabaseJson(SiteDayEvent e) => {
      'id': e.id,
      'project_id': e.projectId,
      'work_date': e.workDate,
      'kind': e.kind,
      'site_closed': e.siteClosed,
      'no_deliveries': e.noDeliveries,
      'no_expenses': e.noExpenses,
      'reason': e.reason,
      'note': e.note,
      'fingerprint': e.fingerprint,
      'amount': e.amount,
      'item_ref': e.itemRef,
      'recorded_by': e.recordedBy,
      'created_at': _timestamp(e.createdAt.toUtc()),
    };

SiteDayEventsCompanion siteDayEventFromSupabaseJson(Map<String, dynamic> row) => SiteDayEventsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      workDate: row['work_date'] as String,
      kind: row['kind'] as String,
      siteClosed: Value(row['site_closed'] as bool? ?? false),
      noDeliveries: Value(row['no_deliveries'] as bool? ?? false),
      noExpenses: Value(row['no_expenses'] as bool? ?? false),
      reason: Value(row['reason'] as String?),
      note: Value(row['note'] as String?),
      fingerprint: Value(row['fingerprint'] as String?),
      amount: Value((row['amount'] as num?)?.toDouble()),
      itemRef: Value(row['item_ref'] as String?),
      recordedBy: row['recorded_by'] as String,
      createdAt: row['created_at'] == null ? const Value.absent() : Value(_localTs(row['created_at'])!),
    );

Map<String, dynamic> siteCloseSettingToSupabaseJson(SiteCloseSetting s) => {
      'id': s.id,
      'project_id': s.projectId,
      'cutoff_minutes': s.cutoffMinutes,
      'supervisor_id': s.supervisorId,
      'backup_id': s.backupId,
      'backup_until': s.backupUntil,
      'updated_by': s.updatedBy,
      'updated_at': _timestamp(s.updatedAt.toUtc()),
    };

SiteCloseSettingsCompanion siteCloseSettingFromSupabaseJson(Map<String, dynamic> row) =>
    SiteCloseSettingsCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      cutoffMinutes: Value((row['cutoff_minutes'] as num?)?.toInt() ?? 19 * 60),
      supervisorId: Value(row['supervisor_id'] as String?),
      backupId: Value(row['backup_id'] as String?),
      backupUntil: Value(row['backup_until'] as String?),
      updatedBy: row['updated_by'] as String,
      updatedAt: row['updated_at'] == null ? const Value.absent() : Value(_localTs(row['updated_at'])!),
    );

MemberSyncStatusCompanion memberSyncStatusFromSupabaseJson(Map<String, dynamic> row) =>
    MemberSyncStatusCompanion.insert(
      userId: row['user_id'] as String,
      companyId: row['company_id'] as String,
      lastSyncedAt: _localTs(row['last_synced_at'])!,
      pending: Value((row['pending_count'] as num?)?.toInt() ?? 0),
    );

// --- Site cash book (app schema v36, 20261111100000_site_cash_book.sql)

Map<String, dynamic> cashMoveToSupabaseJson(CashMove c) => {
      'id': c.id,
      'project_id': c.projectId,
      'holder_id': c.holderId,
      'kind': c.kind,
      'amount': c.amount,
      'moved_on': c.movedOn,
      'note': c.note,
      'recorded_by': c.recordedBy,
      'created_at': _timestamp(c.createdAt.toUtc()),
      'voided': c.voided,
      'void_reason': c.voidReason,
    };

CashMovesCompanion cashMoveFromSupabaseJson(Map<String, dynamic> row) => CashMovesCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      holderId: row['holder_id'] as String,
      kind: row['kind'] as String,
      amount: (row['amount'] as num).toDouble(),
      movedOn: (row['moved_on'] as String).substring(0, 10),
      note: Value(row['note'] as String?),
      recordedBy: row['recorded_by'] as String,
      createdAt: row['created_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['created_at'] as String).toLocal()),
      voided: Value(row['voided'] as bool? ?? false),
      voidReason: Value(row['void_reason'] as String?),
    );

// --- Floor progress for the RERA report (app schema v37, 20261111110000_floor_progress.sql)

Map<String, dynamic> floorProgressToSupabaseJson(FloorProgressData f) => {
      'id': f.id,
      'project_id': f.projectId,
      'block': f.block,
      'floor': f.floor,
      'stage': f.stage,
      'pct': f.pct,
      'as_of': f.asOf,
      'note': f.note,
      'recorded_by': f.recordedBy,
      'created_at': _timestamp(f.createdAt.toUtc()),
    };

FloorProgressCompanion floorProgressFromSupabaseJson(Map<String, dynamic> row) => FloorProgressCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      block: row['block'] as String,
      floor: row['floor'] as String,
      stage: row['stage'] as String,
      pct: (row['pct'] as num).toInt(),
      asOf: (row['as_of'] as String).substring(0, 10),
      note: Value(row['note'] as String?),
      recordedBy: row['recorded_by'] as String,
      createdAt: row['created_at'] == null
          ? const Value.absent()
          : Value(DateTime.parse(row['created_at'] as String).toLocal()),
    );

// --- Change history (app schema v38, 20261111120000_entry_history.sql), pulled only

EntryHistoryCompanion entryHistoryFromSupabaseJson(Map<String, dynamic> row) => EntryHistoryCompanion.insert(
      id: row['id'] as String,
      projectId: row['project_id'] as String,
      sourceTable: row['table_name'] as String,
      rowId: row['row_id'] as String,
      op: row['op'] as String,
      oldJson: jsonEncode(row['old_row']),
      newJson: Value(row['new_row'] == null ? null : jsonEncode(row['new_row'])),
      changedBy: Value(row['changed_by'] as String?),
      changedAt: DateTime.parse(row['changed_at'] as String).toLocal(),
    );
