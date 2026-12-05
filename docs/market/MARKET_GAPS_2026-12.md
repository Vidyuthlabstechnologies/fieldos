# Market-value review, December 2026 (India)

Scope: FieldOS 1.8.3+28 against Onsite (its 12-page product overview) and Powerplay,
for builders with 2 to 15 sites (core) and big contractors (company plans). Internal.
No prices appear here or in the listing copy, by rule.

## Where FieldOS already matches or beats Onsite's deck

Leads and quotations (CRM), design/drawing revisions, punch-in with geofence and selfie,
payroll with payslips, RFQ quote comparison, POs and inventory, budget vs actual and
variance, RA bills with retention, subcontractor work orders, equipment and fuel (money
heads), quality and safety, multi-level approvals, Tally/Zoho/QuickBooks exports, and the
extras Onsite's deck does not show: offline-first sync, five Indian languages, voice DPR,
RERA quarterly pack, cash book, pilot scorecard, free subcontractor/supplier/client
portals, open API with webhooks, office web app.

## Gaps that hurt adoption (ranked)

1. **Store listing is stale.** The copy in `marketing/01-store-listing.md` was written for
   3 languages and the 1.0 feature set. It misses payroll, RFQ, CRM, schedule, RERA,
   Tally export, portals and the 5 languages. Fixed in this PR: `docs/store/LISTING.md`.
2. **No bulk import from Excel/CSV** (workers, materials, vendors, opening stock). Onsite
   sells "transfer data from Excel" as onboarding step 3. A builder with 80 workers will
   not type them. Not built here (touches sync schema and 13-language labels); recommended next.
3. **No in-app WhatsApp support or live training.** Onsite promises a dedicated WhatsApp
   support group and live sessions. FieldOS only has email and bug report. Needs a business
   WhatsApp number from the owner, then a "Chat with us" tile in Settings > Help.
4. **Labour productivity (plan vs actual days per trade/floor)** is shown by Onsite as a
   headline card. FieldOS has the data (schedule + attendance) but no single card.
5. **No in-app "What's new" and no rating prompt.** Cheap retention and store-rating wins
   once there are real customers; ask for the rating only after a happy moment (a sent DPR).
6. **Face-recognition attendance** is claimed by Onsite. FieldOS has selfie + geofence;
   face match was an owner decision not to build. Keep the selfie-proof framing in copy.
7. **Social proof.** Onsite quotes "2,000+ companies, 4.5 rating". FieldOS has none yet;
   the Shanta Sriram pilot should produce the first named quote and a before/after
   scorecard (the Pilot scorecard PDF already exists).

## Positioning to keep

Offline first, Indic voice, numbers that reconcile with Excel/Tally, per-site pricing
that does not charge for every labourer, free portals for subcontractors. Never mention
price in outreach.

## Recommended next builds (low risk first)

1. Excel/CSV import for workers and materials with a preview and reject list.
2. WhatsApp support tile (needs the number).
3. Productivity card on the site dashboard.
4. "What's new" sheet after update; rating prompt after the first sent DPR.
