# Changelog

All notable changes to the **ExtraHelper web app**.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions are patch-level: each release is a batch of related work that shipped together, not a single commit. Dates are ship dates taken from git history. Each release ends with a collapsed **Technical** note listing the commits and the schema, RPC and migration substance behind it.

---

## [Unreleased]

### Fixed
- **Purchasing "You owe" and supplier count cover only the current restaurant.** Someone with purchasing access in two restaurants saw both added together.
  - Technical: migration `20261217100000_purchasing_summary_tenant_scope`; `purchasing_summary` joins `suppliers` on `_tenant`. `supplier_balances()` unchanged. Applied via MCP.

### Added
- **Mobile: Reports, Purchasing, store-room recipes and costing, Online orders, audit log, Cash drawer, Guest reviews and printer setup (mobile 3.1.0).** No web change. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].

### Fixed
- **A bill with nothing left to pay but money already on it can now be finished.** After every dish was voided on a part-paid bill (total NPR 0, NPR 100 paid), checkout showed a dead Confirm button and no Refund or Cancel, so the table stayed held. A **Nothing left to bill** card now offers **Keep as tip & close** (the money stays, becomes tip, the bill closes, the table frees) or **Refund** (after which **Cancel order** frees the table).
  - Technical: migration `20261029090000_close_covered_bill` adds `close_covered_bill(_bill_id)` (security definer; `payment.take`; `open|partial`, not cancelled, no pending payment, net held ≥ total; overage added to `tip_cents` then `recompute_bill`; status `paid`, orders `closed`, table freed; audit `bill_closed_covered`; refuses a credit-stamped bill with a total). Web: `components/checkout/covered-bill-card.tsx`, `closeCoveredBill` in `app/(app)/bill/actions.ts`, `heldCents` (payments − refunds) from `bill/[billId]/page.tsx`; `CancelOrderCard` now also shows on a `void` bill with nothing held.
- **Tables left on credit no longer show "Bill unpaid".** Four legacy credit bills for The Sekuwa Station (Biwas, Samira, Sona ×2) were never stamped as credit, so the board kept two of their tables (A1, C3) held. They are stamped and the tables are Free again.
  - Technical: migration `20261029070000_stamp_legacy_credit_bills` stamps `bills.credit_left_at` on four tenant-confirmed bills and frees tables whose only remaining orders are credit-stamped. Applied via MCP. The Table board already skips credit rows because `withoutCreditTabs` feeds it (4aadde0).
- **Bills left on credit no longer sit on the POS Completed tab.** Leaving a bill unpaid keeps its order `billed` for good, so it showed as "carried over" forever even though the table was free and the debt is collected from Loyalty → Credit. They are now hidden there. Bills left on credit before `credit_left_at` existed carry no stamp and still show until they are settled.
  - Technical: `withoutCreditTabs()` in `lib/pos-constants.ts` filters rows by `bills.credit_left_at` (added to `COMPLETED_ORDER_SELECT`), applied in `app/(app)/pos/data.ts` and the `pos-screen.tsx` refetch. Client-side because a PostgREST filter on the embedded bill would also drop bill-less orders. No schema change.
- **A billed order whose payment was refunded in full can now be cancelled.** Before, a part-paid bill with every dish voided could be neither refunded-and-cancelled nor cancelled, which kept its table occupied. Migration `20261028171015_cancel_order_after_full_refund`: `cancel_order` now checks the money still held (payments minus refunds) instead of "any payment ever". Money still held is still refused. Mobile app gets the matching buttons; see `../extrahelper_flutter/CHANGELOG.md`.

### Changed
- **Mobile: checkout "View bill" button, tighter order screen.** No web change. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].

### Changed
- **Mobile: order screen decluttered** (title no longer truncates, compact category pills, shorter dish tiles, one-row Generate bill + Send). No web change. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].
- **Mobile: Floors & tables screen layout polish** (even grid, icon buttons, no wrapped "Delete"). No web change. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].

### Fixed
- **A billed order whose dishes were all voided can now be cancelled, which frees its table.** Voiding the last dish of a billed order used to leave a zero-total bill that could not be paid, so the table stayed occupied with no way out. A manager can now cancel the order: it voids the bill (or, on a bill shared with other orders, just detaches that order) and frees the table. Checkout shows a **Nothing left to bill** card with a Cancel button, merged bills cancel all their orders in turn, and the billed pane on the POS offers the same. Refused, with a readable reason, when payments are on the bill, when a gateway payment is still pending, or when the bill was left on credit and still has an amount on it.
- **Cancelling an order now returns its ingredient stock.** Cancelling a fired order never reversed the stock the kitchen had deducted, so counts drifted low. It now reverses it the same way a single-dish void does. Orders cancelled before this fix are not corrected; see TASKS.md.
- **Cancelling a bill that carried a coupon gives the coupon use back**, instead of burning one of a capped campaign's redemptions.
- **A cancelled bill can no longer be paid, revived or edited back to life.** Cancelling stamps the bill, and from then on every payment path refuses it: staff payment, points redemption, the public QR/online pay link and the gateway webhook (which audits money arriving on one). A guest-facing pay call on a cancelled order previously could have marked its bill paid, closed the order and freed the table; that hole is closed.

<details><summary>Technical (cancel billed order)</summary>

Migrations `20261028154242_cancel_billed_order`, `..154728_cancel_billed_order_hardening`, `..155314_cancel_restores_stock_credit_guard`, `..155724_record_payment_refuses_cancelled_bill`, `..155924_cancel_releases_coupon`. The last definition of `cancel_order(_order_id, _reason)` (owner/manager only, unchanged): refuses `closed`/`cancelled`; for a `billed` order locks the order and bill rows and requires the bill `open` with no `completed` or `pending` payment, and no `credit_left_at` stamp while `total_cents > 0`; voids live lines; reverses `sale` stock movements with `adjustment` movements referenced `void:<line id>` (skipping lines already reversed) via one data-modifying CTE; then detaches the order (`bill_id = null`, `recompute_bill`) when other live orders share the bill, or sets the bill `void` and deletes its `discounts` rows with a `coupon_id`, decrementing `coupons.used_count` as `remove_coupon` does; `refresh_table_state`; audit row with `bill_id` and `bill: voided|detached`. `leave_bill_on_credit` now sets new column `bills.credit_left_at` (bills left on credit earlier carry no stamp). `record_payment` takes `select ... for update` on the bill and raises `this bill was cancelled` when `bills.cancelled_at` is set (set only by `cancel_order`; a fully refunded `void` bill is not cancelled and stays payable). Migration `..160710_cancelled_bills_stay_cancelled` adds `bills.cancelled_at` and trigger `trg_bills_cancel_marks`: once set, the bill's status can't leave `void` and `cancelled_at` can't change, for every caller (closes `public_pay_order`, `redeem_points_for_bill`, the webhook and direct writes), and `authenticated`/`anon` roles cannot write `cancelled_at` or `credit_left_at`. Pre-existing and untouched: `bills` RLS is tenant-wide (`tenant_all`), so other columns remain writable through the API. Webhook `app/api/webhooks/[gateway]/route.ts` skips the bill roll-up for `void` bills and inserts a `payment_on_void_bill` audit row. UI: `components/checkout/cancel-order-card.tsx` (`CancelOrderCard`, shared `CancelOrderDialog`), `checkout-view.tsx`, `app/(app)/bill/[billId]/page.tsx` (`cancellableOrderIds`), `components/pos/amend-flow.tsx`; `database.types.ts` gained `bills.credit_left_at`. Known gaps: a `pending` payment that never resolves blocks cancel; the web amend-flow button gates on `order.void` while the server checks the owner/manager role; stock for orders cancelled before the fix is not backfilled (8 orders, 117 lines, one tenant).

</details>

- **Mobile: "Generate bill" no longer stays greyed out** once items are sent to the kitchen (served or not). No web change. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].

<details><summary>Technical</summary>

Flutter-only fix (`CartController.hasUnsent`); web `amend-flow.tsx` and the billing RPCs were already correct.

</details>

### Added
- **Reservations and floor/table admin on the mobile app.** The phone now has a Reservations board (create, confirm, seat, no-show, cancel) and a Floors & tables screen (add floor, add table, delete, QR). The web's booking and table actions now run through the same server functions, so a booking made on either side follows the same rules. No web screen changed. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].

<details><summary>Technical</summary>

Migration `20261026173923_mobile_tables_reservations_rpcs`: new RPCs `create_floor`, `create_table`, `delete_table`, `create_reservation`, `set_reservation_status` (security definer, authenticated only, audit_logs on each). The web server actions now call them too (`createReservation`, `setReservationStatus` in `app/(app)/reservations/actions.ts`; `createFloor`, `createTable`, `deleteTable` in `app/(app)/tables/actions.ts`), so both clients share one set of rules; `lib/supabase/database.types.ts` gained the five signatures. Behaviour changes on the web: a booking reuses the guest by phone instead of adding a customer row each time; party size is capped at 50; reservation status moves are validated server-side (pending → confirmed|cancelled, confirmed → seated|no_show|cancelled); seating goes through the RPC and writes an audit row; deleting a table with an open order is refused. Direct writes to these tables through the API are still allowed by tenant-only RLS — tightening that is a separate change.

</details>

- **Create a login for an invited co-owner.** An Owner-role invite now has **Create login** like any other invite: set or generate a password and they become an active owner at once. Only for invites with no account yet; an existing owner's password still can't be set by another owner.

<details><summary>Technical</summary>

Migration `20261017100000_owner_invite_login` drops the `base_role = 'owner'` refusal from `assert_can_create_invite_login` (the existing-account check stays). `staff-tab.tsx` shows the button for any invite.

</details>

- **A one-page way for a guest to leave you a Google review.** Turn it on in Settings → Reviews, paste your Google listing, and you get a printable QR for the table or the till. A guest who scans it picks a rating, taps what stood out — the food, the service, the wait, the price — and gets a ready-written review they can edit before posting. Every draft is worded differently, so a run of reviews never reads like the same message copied out, which is what gets them removed. The rating and review count from your listing can be shown at the top; leave them blank until you have checked, and nothing is shown rather than a zero. A guest who picks three stars or fewer is asked what could be better instead, and can be offered your phone number — but the button to post on Google is exactly the same as it is at five stars. Steering unhappy guests away from your listing is against Google's rules, so the page does not do it. This is separate from the star feedback on the dine-in QR menu, which stays private to you.
- **Flyers tab and coupon numbers on the mobile app.** App-only change, no web or server change: the phone's Coupons screen now has the Flyers tab (runs, codes, QR, pause/resume, edit, hand-out marks, CSV), the design step of the wizard (upload a picture, place the code and QR), flyer PDFs (whole run, proof, single code) and the stats strip. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].

<details><summary>Technical</summary>

Uses the existing RPCs `list_flyer_designs`, `save_flyer_design`, `delete_flyer_design`, `coupon_stats`, `list_coupon_batches`, `get_batch_codes`, `create_coupon_batch`, `update_coupon_batch`, `set_batch_active`, `mark_coupon_shared`; no migration, no new permission key.

</details>

### Fixed
- **A table with a part-paid bill reopens its order instead of starting a new one.** Once a guest had paid part of a bill, tapping the table on the POS board started a second order on a table still mid-payment, and the order screen offered no way back to the bill. The table now shows "Bill unpaid", opens its order, and the order screen has **Finish the bill** for open and part-paid bills.

<details><summary>Technical</summary>

`components/pos/table-tab.tsx`: the unpaid-table map accepts bill status `open` or `partial` (was `open` only). `components/pos/amend-flow.tsx`: the billed footer branch and the "Billed · …" label cover `partial` too, using `billStatusLabel(billStatus)`. A part-paid order still takes no new items (`addable` is unchanged, matching the database). No migration.

</details>

- **On-screen receipt and checkout invoice group lines like the printed slip.** Same-price lines with different add-ons stay separate in `/receipt/[billId]` and the checkout preview; one shared `groupParticulars`, totals unchanged.
- **Printed bills list same-price lines separately when their add-ons differ.** The slip folded two such drinks into one row while the checkout screen kept them apart. Now both agree; totals unchanged. (`lib/print/docs.ts`, `job-render.ts`.)
- **Kitchen Display buttons were missing.** The Kitchen Display showed only a status label and Print, with no way to start, ready or serve a dish. The per-dish buttons, the pencil, **Bump all**, cancel and recall are back for anyone with the kitchen-bump permission (and cancel for those who can void). Cashiers can still watch the board but not move dishes.

### Added
- **Availability windows are enforced when ordering.** `item_available_now` (tenant timezone, overnight windows, no rows = always available) gates `place_staff_order`, `amend_order_add_item`, `place_qr_order` and `place_online_order` (error 22023, hint `item_unavailable`, names the dish and when it is back); `qr_menu` and `storefront_menu` hide such items; `unavailable_items()` feeds the POS, where the tile greys out with a clock icon and "Back …". Migration `20260930160000_enforce_item_availability`. Per item only; combos are still data only (no combo link on `order_items`).
- **Own permission for marking dishes sold out (86).** New key `menu.86` (Menu group). Owner, manager and kitchen get it by default and existing roles were backfilled, so nobody loses the button. `set_item_86` checks the key; the menu 86 buttons and the KDS 86 board follow it. Migration `20260930150000_menu_86_permission`.
- **Change a whole ticket's status from the Kitchen Display.** The status label at the bottom of each ticket is now a menu, like the one on the POS Kitchen tab: pick New, Cooking, Ready or Served, including going back a step.

### Added
- **Flyer defaults and date checks.** A new run starts **today** and ends in **30 days**, and the QR defaults to **Code only** (works at the counter with the POS app; switch to the storefront link per design). **Never expires** leaves the end open. The form checks as you type and keeps **Create run** off until it is right: a name, 1 to 1000 flyers, a 2 to 8 character prefix, a discount above zero (and at most 100%), an end date that is not before the start and not already past. Renaming an expired run still works. The server repeats the past-end check.
- **New flyer run is a two-step popup, and everything stays editable.** Press **New run**: step 1 is the deal (name, how many, prefix, discount, dates); the run is saved the moment you continue, so closing the popup never loses it. Step 2 is the design: pick a **saved design** from a gallery of thumbnails, or upload a new picture, place the code and QR, and **Save design and finish**. A run with no design says "No design yet" and can be finished later. Each run's **⋯** menu has **Edit name and dates** (the codes, prefix and discount are printed, so they stay fixed; the new dates carry onto every code), **Change design** and **Pause run**. Editing a saved design and pressing Save updates it for every run that uses it; **Save as a new copy** keeps the original. The always-open create form is gone, and the page now has two steps: runs, then print or share.
- **Flyer designs are saved.** Upload your flyer once, place the code and QR, name it and press **Save design**. It is kept on the server with your runs, so next login, another computer or a phone opens a run with its design already loaded and **Share** and **Save** work straight away. Pick any saved design from the list for a new run, change it and **Save changes**, or **Delete** it (your runs and codes stay). Needs permission to manage coupons to save; anyone who can see coupons can use a saved design.
- **Coupons has two tabs: Coupons and Flyers.** The Flyers tab opens with your newest run already selected (the old "Use for flyers" button is now a plain **Select**). Step 3 is **Print or share**:
  - **Print the run:** one PDF (a page per flyer), a one-page proof, a codes sheet, and **Share PDF** to send the whole run to your printer from a phone.
  - **Share one by one:** **Share next flyer** hands a picture of that flyer, with its own code and QR, to the phone's share sheet (WhatsApp, Messages, AirDrop). On a computer it saves the picture instead. **Send text on WhatsApp** opens a chat with the offer and your menu link written out, to a number if you type one. Each code is marked **Shared** so you never send the same one twice; filter by Not shared / Shared / Redeemed.
- **Coupon totals and your flyer runs on the Coupons page.** Five cards sit on top: **Active**, **Redeemed** (with how much has been given away), **Used up**, **Expired** and **Paused**. They count campaign coupons and every printed flyer code together. Below them, a **Flyer print runs** table shows each run with how many flyers were printed, redeemed and are left. The coupon list itself still shows campaigns only, and says so when there are none.
- **Flyer print runs.** **Coupons → Flyer print runs** makes hundreds of flyers that each carry their own code and QR. Create a run ("Dashain flyers", 300 flyers, 10% off, valid through 25 Oct, dine-in only), upload your flyer image, and drag two boxes onto the blank coupon-code field and the white QR square. Download one PDF with a page per flyer, plus a CSV of the codes. Every code works **once**, so a photographed flyer can't be reused, and the run's table shows printed / redeemed / left. **Pause** a run if a stack of flyers goes missing. Staff scan the QR or type the code at checkout exactly as before; the phone app needs no update. The runs don't crowd the Coupons list.

<details><summary>Technical — KDS permissions</summary>

- `app/(app)/kds/page.tsx` now reads `getMyPermissions(tenantId)` and wraps `KdsBoard` in `PermissionProvider`. The layout's provider only wraps the sidebar, so `useHasPermission("kds.bump")` and `("order.void")` read the empty default set on `/kds` and `canBump`/`canVoid` were always false.
- `components/kds/ticket-card.tsx`: footer badge becomes a `DropdownMenu` over `KOT_FLOW` calling `onBump(status)` (`set_kot_status` RPC), shown only when `canBump` and not muted.

</details>

<details><summary>Technical — coupon batches, flyer PDF</summary>

- `20260930100000_coupon_batches.sql` (+ `coupon_batches_fix_codegen` applied via MCP, same function body now in the file): table `coupon_batches` (RLS select behind `coupons.view`, writes revoked), `coupons.batch_id` (cascade). `create_coupon_batch(…11 args)` (`coupons.manage`, 1–1000 codes, prefix `^[A-Z0-9]{2,8}$`) inserts `PREFIX-XXXXXX` rows with `usage_limit = 1` from a 31-char alphabet with no 0/O/1/I/L, and tops up on `on conflict do nothing` until full. Bytes come from `gen_random_uuid()` (core, CSPRNG; `gen_random_bytes` is out of `search_path`). **Trap:** the first draft used `cross join lateral (select decode(md5(gen_random_uuid()::text)))` with no reference to the outer row, so Postgres evaluated it once and every code was identical; `|| g::text` ties it to the row. `list_coupon_batches`, `get_batch_codes`, `set_batch_active` (audited). `list_coupons` is redefined (same signature) with `batch_id is null`, so the web board and the phone's Coupons screen are unchanged.
- Verified on the live tenant in a rolled-back transaction as the owner: 500 rows, shape and `usage_limit` ok, hidden from `list_coupons`, a second run with the same prefix collided with nothing (1000 distinct), the kitchen user was refused. No fixture rows left behind.
- Web: `/coupons/flyers` (`components/coupons/flyer-studio.tsx`, `flyer-editor.tsx`), `lib/flyer.ts` (placement as fractions of the image, QR module runs), `lib/flyer-pdf.ts` (`pdf-lib`, new dependency). The template is embedded once and each page references it; the QR is vector rectangles, merged per horizontal run. 500 pages build in about 3.5 s and 4.3 MB. The QR payload is `/s/{slug}?coupon=CODE` (or the bare code), error correction M; a sample page's QR decoded with `jsqr` back to the exact payload. The page refuses to export a storefront link from a localhost / private origin.
- Placement is kept in `localStorage` per template file; the template never leaves the browser.
- `lib/coupon-constants.ts`: `todayInZone()` and `addDays()` (calendar maths, no zone), checked for Kathmandu rolling past midnight before UTC, month ends and a leap year. `RunForm` computes "today" once when it opens. Open end = null `valid_to`, already a no-expiry case in `_coupon_lookup`.
- `20260930140000_update_coupon_batch.sql`: `update_coupon_batch(batch, name, valid_from, valid_to)` (`coupons.manage`, rejects a blank name and an end before the start, audited) updates the batch and every code in it. Verified rolled back: 100/100 codes carried the new name and window; bad window, blank name and an outsider all refused.
- Web: `run-form.tsx` (create or edit; edit shows only name and dates), `design-gallery.tsx`, and the studio's popup (`Dialog size="full"`, steps `details` then `design`). Selecting a run loads its linked design, and a run with none clears the previous run's picture rather than showing it for the wrong run. `couponDayInput()` turns a stored bound back into a date-input value in the tenant zone (the end bound reads as the last day it covers).
- `20260930130000_flyer_designs.sql`: private bucket `flyer-templates` (5 MB, jpeg/png), path `{tenant_id}/{random}.{ext}`; policies call `may_use_flyer_template(name, perm)` (text compare of the first folder against `current_tenant_ids()`, so a malformed folder is false rather than a cast error): read `coupons.view`, insert/delete `coupons.manage`. Table `flyer_designs` (placement jsonb, mode, link_base; RLS select only), `coupon_batches.design_id` (set null on delete). RPCs `save_flyer_design` (create or update, null image keeps the stored one, refuses another tenant's path, optionally links a run, audited), `list_flyer_designs`, `delete_flyer_design` (returns the path so the action removes the file). `list_coupon_batches` gained `design_id` (drop + create + re-grant). Verified rolled back: save, update keeps image, link to run, other-tenant path refused, no-image create refused, outsider refused; and as the real `authenticated` role the bucket accepts own-folder writes and refuses another tenant's, outsiders read nothing.
- Web: `saveFlyerDesign` / `deleteFlyerDesign` server actions (upload under a fresh name, remove the old picture only after the row points at the new one, remove the new one if the RPC fails). The page signs every design's picture (1 h) and the studio fetches it into a blob, so the canvas behind Share/Save is not tainted by the storage origin. The newest run's design loads on mount; selecting a run loads its design. `parsePlacement` validates placement on the server and client. The saved link address is stored with the design.
- `20260930120000_coupon_shared.sql`: `coupons.shared_at`; `mark_coupon_shared(batch, code, shared default true)` (`coupons.manage`, audited by the permission check, refuses a code outside the run); `get_batch_codes` and `list_coupon_batches` gain `shared` and so were **dropped and recreated** (`create or replace` cannot change a result type), then re-granted by full signature. Verified in a rolled-back transaction: mark, unmark, unknown code refused, non-member refused. `shared_at` never affects redemption.
- Web: `components/coupons/coupon-tabs.tsx` (real links, `aria-current`), `lib/flyer-image.ts` (one flyer as a JPEG on a canvas from the same placement fractions as the PDF, capped at 1400px wide), `lib/flyer-share.ts` (`navigator.share({files})` with `canShare` check; AbortError means cancelled; `wa.me` text link). The newest run's codes are fetched on the server so the page opens ready. Not exercised in a browser here: the canvas picture and the share sheet are type-checked only.
- `20260930110000_coupon_stats.sql` (+ `coupon_stats_permission_guard` applied via MCP, folded into the file): `coupon_stats(_tenant)` counts coupons per state over `coupons` (campaign and batch rows) plus redemptions and discount given from `discounts`. The CASE order is `couponStatus()` in `lib/coupon-constants.ts` (paused, used up, expired, scheduled, active); change one, change the other. First draft returned the redemption totals to users without `coupons.view`; both totals now sit behind `has_permission`. Verified read-only on the test tenant: owner `active=100`, a non-member gets zeros, and no rows were written. The Coupons page shows `coupon_stats` and `list_coupon_batches` above the board (`coupon-stats.tsx`, `flyer-runs-card.tsx`).
- `tsconfig.json` now excludes `supabase/functions`. `next build` type-checked the Deno Edge Function added on 28 Sep (`npm:` import, `Deno` global) and failed, so no production build of `main` could pass since then. `tsc --noEmit` flagged the same errors all along.

</details>

### Fixed
- **A refund no longer reopens a paid bill.** Give NPR 10 back on a bill paid in full and the bill stayed "Part paid": it sat in the outstanding-credit list with nothing owed, the checkout offered the payment form again, and — worse — the whole bill vanished from that day's sales report while the refund was still deducted. A partial refund now leaves the bill as it was; a refund of everything still voids it. The two bills this had already happened to (28 Sep) are back to Paid and back in the report.

<details><summary>Technical — refund_payment status</summary>

- `20260929090000_refund_keeps_bill_paid.sql`: `refund_payment` (same 4-arg signature as `20260815032537`, so `create or replace`, grants stand) no longer re-derives status from `payments − refunds` vs total. It reads the row's status with the lock, and only when the net after this refund is ≤ 0 sets `void`; otherwise the status is returned unchanged. Every other reader (`record_payment`, `redeem_points_for_bill`, `daily_report_core`, `customer_credit_summary`, both checkouts) already computed "paid" from completed payments alone — the writer was the odd one out.
- Backfill: bills `status = 'partial'` whose completed payments cover the total and that carry a refund → `paid`. 2 rows on the live tenant.
- Still open (pre-existing): a full refund voids the bill, so the report drops the sale *and* subtracts the refund. See `TASKS.md` → Refunds.

</details>

### Added
- **Coupons for the flyer.** **Coupons** (under Insights) is where a campaign code lives: "10% off", a minimum order if you want one, once per customer, dine-in or delivery only, a start and end day, a usage cap. Leave the code blank and one is made for you (`SAVE10-7KQ2`). Each coupon has a **printable QR**: scanning it opens your online menu with the code already noticed, so the guest sees "SAVE10-7KQ2 · −NPR 120" before they order. The code typed by hand works too, on the guest pages and at the POS checkout. Pause, resume, edit; delete only while nobody has used it.
- **Staff passwords from the phone.** The mobile app's Team screen gets **Set password** / **Create login** (owner only), backed by a new Edge Function `set-member-password` that runs the same owner-only checks as the web's Team page under the caller's login before touching the account. Nothing changes on the web.
- **Coupons on the phone too.** The mobile app (next TestFlight build after 1.0.16) has the same Coupons screen: list with status, new / edit / pause / delete, and the flyer QR to show a guest or share as a picture. Same permission keys, same server functions — nothing new on the server. See `../extrahelper_flutter/CHANGELOG.md`.
- **Checkout knows the coupon.** The Discount line reads "Discount · SAVE10-7KQ2", and **Remove coupon** takes it back off and hands the use back to the campaign. A code that is paused, expired, used up, under the minimum, for the wrong order type, or already used by this customer says so in a sentence, next to the field.
- **Guests pay the discounted figure.** "Pay now" on the QR page and the storefront shows the server's own quote for the order, and the bill built a moment later carries the same discount. A code typed but never checked is still applied, and the button names what the card is charged.
- **A QR table is dine-in.** A coupon limited to dine-in works at a table that ordered by QR; the form offers dine in, takeaway and delivery only.

### Fixed
- **Coupon codes never worked.** The July coupon RPC read columns the table did not have, so every typed code failed with a database error; nobody noticed because nothing could create a coupon. The web and mobile checkout fields now do what they always claimed.
- **A waiter could insert a discount.** `coupons` and `discounts` accepted direct inserts from any tenant member through the API, bypassing the manager gate. Both are read-only now; every write goes through a permission-checked, audited function.

### Known gaps
- The mobile app's coupon field works as of this deploy (same RPC), but **scanning** the flyer QR from the app and removing a coupon there ship with the next app build.
- "Once per customer" needs a customer on the order: a phone number online, or a customer attached at the POS. A QR guest who never gives a name can't be told apart. An order that is placed but not yet billed counts as a use, so two online orders from one phone a minute apart can't both take the discount.
- A voided bill keeps its redemption; a second round on a QR table within six hours cannot carry a second coupon.
- Custom roles (not the built-in Owner / Manager) need **See coupons** and **Create, edit and delete coupons** granted from Users & Roles, as with every earlier key.
- The mobile app's typed coupon field works as of this deploy; **Scan** and **Remove coupon** in the app ship with the next build (patch delivered to the app repo).

<details><summary>Technical — set-member-password Edge Function</summary>

- `supabase/functions/set-member-password/index.ts` (first Edge Function in the project; deployed 2026-09-28 with `verify_jwt: true`). Mirrors `setMemberPassword` / `createInviteLogin` in `app/(app)/team/actions.ts` step for step: password rule, `assert_can_set_member_password` / `assert_can_create_invite_login` under the caller's JWT (anon key + forwarded `Authorization`), then the service-role write, then the `password_reset` audit row. Body `{tenant_id, password, user_id | email}`; `200 {ok, email}` or `4xx {error}`. The web actions are unchanged.

</details>

<details><summary>Technical</summary>

- Shipped in [#17](https://github.com/D-Raj-Grg/ExtraHelper/pull/17) (`c7356dd` feature, `e63c2b2` second-pass fixes, `cf79216` regenerated types; merge `882cec0`). **Applied to the project** as remote migration `20260928131347_coupons`, same body as `supabase/migrations/20260928120000_coupons.sql`; `lib/supabase/database.types.ts` regenerated from the live schema afterwards.
- Before applying, the full migration plus fifteen checks on synthetic rows ran against the real schema in one batch ending in `raise exception` (all rolled back): build/redeem 200/1800, lapse path, preview, usage cap, QR placement + table lock, generator, permission gates. That run caught one bug the review had missed — the pending-stamp check counted the order being quoted, so a once-per-customer coupon quoted gross to an online guest — fixed by `_coupon_lookup(…, _order uuid default null)`, which the quote and the settle pass their own order to. Live catalog after apply: 15 functions at the intended signatures, `coupons` / `discounts` select-only, 20 system-role grants, 0 legacy coupon rows.
- Second-pass fixes (`e63c2b2`): `apply_coupon` says "already on this bill" before the lookup; once-per-customer also counts a pending stamp on another order; the one-coupon-per-table check is bounded to a 6-hour visit; `qr` folds into `dine_in` for the order-type rule; `upsert_coupon`'s rename path catches the unique violation; `coupons_code_shape` added `not valid` then validated; `?coupon=a&coupon=b` (array) no longer crashes the guest pages; new `quoteOrder` action in `app/pay/actions.ts`; `coupons.sh` assertion and PostgREST status (403, not 401) fixed.

- Migration `20260928120000_coupons.sql`: `coupons` keeps the live column names (`is_active`, `valid_from`, `valid_to`, `usage_limit`) and gains `name`, `min_subtotal_cents`, `once_per_customer`, `order_types order_type[]`, `created_by`, `updated_at` + checks; `discounts.coupon_id` (FK `on delete restrict`) with a partial unique index on `(bill_id) where coupon_id is not null`; `orders.coupon_code`. RLS: `tenant_all` dropped on `coupons` (select behind `coupons.view`) and `discounts` (member select); table-level insert/update/delete revoked from `anon`, `authenticated`. Permissions `coupons.view` / `coupons.manage`, backfilled onto system owner/manager roles. Functions: `_coupon_discount_cents`, `_coupon_lookup`, `_redeem_coupon_on_bill(bill, coupon, strict)`, `_settle_pending_coupon` (internal, revoked from all); `apply_coupon(uuid, text)` same signature, body replaced; new `remove_coupon`, `upsert_coupon` (13 args), `delete_coupon`, `list_coupons`, `public_coupon_preview` (anon). `place_qr_order(uuid, jsonb, text default null)` and `place_online_order(…, jsonb, text default null)` dropped and recreated, re-granted to `anon, authenticated` by full signature. `_build_bill_for_order`, `add_order_to_bill`, `public_bill_quote` replaced in place (same arity). Audit actions `coupon_saved`, `coupon_deleted`, `coupon_lapsed`.
- Web: `app/(app)/coupons/*`, `components/coupons/*`, `components/qr-card.tsx` (from `table-qr.tsx`), `lib/coupon-constants.ts`; `ORDER_TYPES` exported from `lib/order-constants.ts`; checkout `totals-panel` / `checkout-view` / bill page + `removeCoupon` action; `qr-order`, `cart-review-dialog`, `storefront`, both guest pages read `?coupon=`; `previewCoupon` in `app/t/actions.ts` and `app/s/actions.ts`. Tests: `supabase/tests/coupons.sh`, `rls_isolation_test.sql`.

</details>

- **Gross profit, without weighing a single ingredient.** A small kitchen knows what a plate costs — Chicken Momo 90, Buff Choila 170, a full 8848 at 900 and a quarter at 225 — but won't map every dish to grams of onion. **Inventory → Costing** is a single table: every dish with a cost box, and an indented row per size (Full / Half / 90 ml…) so a portion can carry its own cost or fall back to the dish cost × its portion scale. Each row shows the effective cost and a margin badge (good / watch / thin, icon plus colour). A coverage bar says how many dishes are still uncosted.
- **Cost price on the dish editor** (web and mobile), right under Price, for the odd change without opening the Costing table.
- **Reports show what you earned, not just what you took.** The **Sales** tab gains **Gross profit**, **Margin** and **Cost of goods** tiles with previous-period deltas; **Top items** gets Cost and Profit columns (table and CSV). **Day close** gains Gross profit and Margin tiles, Cost of goods and Gross profit lines in the sales breakdown, an **After expenses** line (gross profit minus the day's logged expenses), Cost/Profit on top items, and a **Profit** column on the order ledger with cost, profit and margin in each order's detail sheet. Margin is on net item sales (subtotal − discount); tax, service and tip are pass-through.
- **Uncosted is never zero.** A sold line with no cost is counted and flagged ("N sold lines had no cost — enter costs in Inventory → Costing"), and a top item with any uncosted line shows "—" rather than a flattering margin.
- **Apply costs to past sales.** Lines ordered before a cost existed carry none; a button on the Costing tab stamps today's cost onto them so earlier days show profit. Lines that already have a cost are untouched.
- **Add-ons are costed too.** The Costing tab has an **Add-on costs** section; a sold dish adds each add-on's cost, and an add-on with no cost makes that line uncosted rather than quietly free. Add-ons mapped to ingredients fall back to that recipe cost.
- **Refunds come off the top.** Gross profit is net item sales minus refunds minus cost of goods; Day close shows a Refunds row in the sales breakdown when there were any. Top-item profit shares a bill-level discount across the lines on that bill, so the item list reconciles with the headline.
- **New permission: See dish costs & profit.** Owner-only by default — managers and everyone else see the same reports without the cost side, and never see the Costing tab or the Cost field. Grant it from Users & Roles like any other key.

### Known gaps
- **Web vs mobile.** Web has everything above. The mobile app has the Cost price field on the dish editor and the Gross profit / Margin / top-item profit on Day close; it has no Costing table, and per-size and add-on costs are web-only.
- The printed Z-report never carries profit, whoever queues it — the print queue is drained by any member.
- The dashboard and the bill page don't show profit yet. The mobile app shows it on Day close only and has no Costing table.
- Cost is stamped when the line is ordered. Changing a dish's cost later doesn't rewrite open or past lines — use "Apply costs to past sales" for lines that have none.
- Headline gross profit counts only the sold lines that have a cost; the report says how many had none.

<details><summary>Technical</summary>

- Migration `20260928093000_dish_cost_followups.sql`: `modifier_costs(modifier_id pk)` (same RLS/grant shape), `effective_modifier_cost_cents`, `order_item_unit_cost_cents(order_item_id)` = portion cost + Σ add-on cost × qty (null if any part unknown), `recompute_order_item_cost` shared by `trg_order_item_cost` and the new `trg_order_item_modifier_cost` (AFTER INSERT/UPDATE/DELETE on `order_item_modifiers`, since add-ons land after the line); `set_modifier_cost`; backfill and existing add-on lines re-stamped through the same function. `report_sales` dropped/recreated with `refunds_cents`; gross = net − refunds − cogs, margin on net − refunds; `report_top_items` and `daily_report_core` allocate `bills.discount_cents` pro rata by line total for `profit_cents`; `daily_report_strip_profit` also strips `refunds_cents`. `role_permissions` gets `profit.view` for every role with `base_role = 'owner'`, custom ones included. Live check: line 5000 → add-on uncosted → line uncosted → add-on 300 × 2 → 5600 → add-on removed → 5000.
- Migration `20260928092000_dish_cost_tables.sql` (after review): costs moved off `menu_items` / `item_variants` / `order_items` into `menu_item_costs(item_id pk)`, `item_variant_costs(variant_id pk)`, `order_item_costs(order_item_id pk)`, each with `tenant_id` and a SELECT policy `has_permission(tenant_id, 'profit.view')`; no INSERT/UPDATE/DELETE granted to any API role, so the definer RPCs and the trigger are the only writers and a member cannot read or PATCH a cost through the table API. Part-1 columns copied across (502 snapshot rows) and dropped. Trigger becomes AFTER INSERT OR UPDATE OF item_id, variant_id and upserts/deletes the `order_item_costs` row (a line turned custom loses its cost). `bi.qty::bigint × unit_cost_cents` in every COGS sum (overflow). Clients read costs through PostgREST embeds (`menu_item_costs(cost_cents)`, `item_variant_costs(cost_cents)`, `order_item_costs(unit_cost_cents)`) and only request them when the caller holds the key, so the RSC payload never carries a cost for a non-permitted viewer.
- Migration `20260928090000_dish_cost_schema.sql`: `menu_items.cost_cents`, `item_variants.cost_cents` (nullable, `>= 0`), `order_items.unit_cost_cents`. Permission `profit.view` (grp Reports, sort 345); `default_role_permissions` manager branch now excludes `billing.view` and `profit.view`; `role_permissions` backfilled for system owner roles only. `effective_item_cost_cents(_item_id, _variant_id)` (security definer, EXECUTE revoked from every role): variant cost → item cost × `recipe_scale` → recipe Σ qty × ingredient cost × scale → null. `trg_order_item_cost` BEFORE INSERT OR UPDATE OF item_id, variant_id stamps `unit_cost_cents` on every insert path (custom lines stay null; an explicit value on insert is kept). RPCs `set_item_cost(uuid, integer)`, `set_variant_cost(uuid, integer)` (audit `cost_change` with from/to), `backfill_order_item_costs(uuid) → integer` (audit `cost_backfill`) — all `has_permission(_, 'profit.view')`, revoked from `public`/`anon`, granted to `authenticated`. Migration-time backfill stamped 502 of 668 past item lines from recipe costs across all tenants.
- Migration `20260928091000_profit_reports.sql`: `report_sales` and `report_top_items` **dropped and recreated** (return type changed; grants re-issued by full signature). `report_sales` adds `net_sales_cents, cogs_cents, gross_profit_cents, margin_pct, uncosted_lines`, null without `profit.view`. `report_top_items` adds `cost_cents, profit_cents` (null without the key or when `bool_and(unit_cost_cents is not null)` fails). `daily_report_core` gains a `cogs` CTE, the five `sales` keys and per-item cost/profit; new `daily_report_strip_profit(jsonb)`; `daily_report` strips unless `profit.view`; `daily_report_for_print` always strips. `dashboard_summary` untouched.
- Verified on the live project inside a rolled-back transaction: base 90000 → half-scale variant 45000 → variant override 12345; wrong-item guard and null item → null; trigger stamps the variant cost and leaves a custom line null. `daily_report_core` for today returned cogs/gross/margin 79.8% with one uncosted line; the stripped payload has no `cogs_cents`. Security advisor: no new finding class (the three RPCs join the existing house-wide "security definer executable by authenticated" list, gated inside).
- Web: `components/inventory/costing-tab.tsx` (new; `CostInput` re-keyed on server value, `effectiveCost()` in `components/inventory/types.tsx` mirrors the SQL chain for display), `InventoryManager` Costing tab behind `canViewProfit` (`getMyPermissions` in `app/(app)/inventory/page.tsx`); server actions `setItemCost`, `setVariantCost`, `backfillOrderItemCosts` in `app/(app)/inventory/actions.ts`. Menu: `cost_cents` in both selects, Cost price `Field` in `AddItemSheet`/`ItemEditorBody` (gated), `updateItem.costCents` and `createItem` cost go through `set_item_cost`, never the table patch. Reports: `components/reports/profit.tsx` (new plain module: `TopItemsTable`, `UncostedHint`, CSV helpers, `marginLabel`), `StatTiles` `hint`, `sales-tab.tsx` / `day-close.tsx` tiles and rows, `day-order-utils.ts` `orderCost` / `orderProfit` / `uncostedLineCount`, `DayOrdersTable` Profit column + detail footer; `app/(app)/reports/day/page.tsx` selects `unit_cost_cents` only with the key.
- `lib/supabase/database.types.ts` regenerated. `tsc`, `eslint` (changed files), `check:rsc`, `npm run build` clean.

</details>

---


### Changed
- **POS opens on the Table view.** The floor is where a shift starts, so `/pos` now lands on **Table** instead of Orders. The Orders pane is still one tap away and `/pos?tab=orders` deep-links to it.

### Added
- **See what a guest owes.** Leaving a bill unpaid always required a guest, but nothing showed what they owed afterwards. **Loyalty & CRM** now has a **Credit** column (amount and number of unpaid bills), the total outstanding across all customers at the top of the list, and debtors sort first. Customers who owe money appear on the page even if they aren't among the newest 50.
- **Customer drawer.** Tap a customer's name to open their history: outstanding credit, each **unpaid bill** (date, table, top items, amount owed, what's already been paid) with a **Collect** button that opens the checkout, and their **past paid orders**. Collect shows only for people who can take payments.
- **Checkout warns before extending more credit.** When the attached customer already owes on other bills, the customer panel shows a red **Owes …** badge with the amount and how many bills, so the cashier decides with eyes open. The bill being settled is not counted against itself.
- **Reports → Customers** gains a **Credit outstanding now** tile and an **Outstanding now** column. These are not bounded by the report dates — a debt is owed today whenever it was run up.

### Known gaps
- Credit lives on the Loyalty page, so it needs the loyalty feature and `loyalty.view`. There is no separate Customers page yet.
- Partial repayment still happens through the bill's checkout; there is no standalone "pay down credit" ledger.
- The mobile app doesn't show credit yet.

<details><summary>Technical</summary>

- Migration `20260927100000_customer_credit.sql`: two `security invoker`, `stable` SQL functions. `customer_credit_summary(_tenant) → (customer_id, outstanding_cents, unpaid_bills, oldest_unpaid)` sums `bills.total_cents − completed payments` over `open|partial` bills, attributing each bill to the first non-cancelled order's `customer_id`; gated on `checkout.view` OR `loyalty.view`. `customer_bill_history(_tenant, _customer, _limit=50) → (bill_id, created_at, status, total_cents, paid_cents, outstanding_cents, table_label, items_summary)` lists non-void bills newest first with a top-3 `bill_items` summary; gated on `loyalty.view`. EXECUTE revoked from `public, anon`, granted to `authenticated`. No ledger table — the debt is inferred, exactly as `leave_bill_on_credit` leaves it.
- `lib/customer-credit.ts` `indexCredit()` normalises the summary rows into a `Map` + total; used by `app/(app)/loyalty/page.tsx`, `app/(app)/bill/[billId]/page.tsx` and `components/reports/customers-tab.tsx`.
- New `components/customer-drawer.tsx` (Sheet) fed by server action `customerHistory` in `app/(app)/loyalty/actions.ts`. `components/loyalty-manager.tsx` gains the Credit column, total line, debtor-first sort and the drawer trigger; page passes `currency` and `canCollect` (`payment.take` via `getMyPermissions`).
- `CheckoutCustomer` gains `owesCents` / `unpaidBills`; the bill page subtracts the current bill's own outstanding before passing them. `components/checkout/customer-panel.tsx` renders the destructive badge.
- POS: default `"table"` in `app/(app)/pos/page.tsx`, `components/pos/pos-screen.tsx` (initial state and the bare-URL branch of `selectTab`), and `table` moved first in `components/pos/pos-tabs.tsx`.
- `lib/supabase/database.types.ts` regenerated. Verified both RPCs over `execute_sql` as the Sekuwa owner (two debtors, totals match bill − payments). `tsc`, `eslint`, `check:rsc`, `npm run build` clean.

</details>

---

### Added
- **Customers can be edited, merged and deleted.** On **Loyalty & CRM**, every customer row has an actions menu: **Edit** (name, phone, email), **Merge into another customer** (when one person was saved twice — their orders, reservations, feedback and points move to the one you keep), and **Delete** (asks first, and says what is lost: past orders keep their totals but lose the name; points and points history go). Owners and managers by default, via the **Manage customers** permission. Every change is in the audit log.
- **One phone number is one customer.** Typing a phone with the country code, without it, or with spaces and dashes now finds the same customer at the POS, on the bill, in the storefront and in reservations, instead of creating a duplicate. **Settings → General → Phone country code** tells the app which prefix to ignore (filled in from your currency for existing restaurants; blank means compare as typed).
- **POS: Table tab first, Takeaway on the board.** The Table tab now leads the POS, and a **Takeaway** card sits at the end of the floor grid, so a counter order starts with one tap. In the New order dialog, Takeaway is a chip in the same grid as the tables.

### Security
- The `customers` table no longer accepts updates or deletes from the API. Before this, any signed-in staff member could change or remove a customer with no role check and no audit entry. Changes now go only through the audited, permission-checked functions.

<details><summary>Technical</summary>

- Migration `20260927090000_customer_manage.sql`: `tenant_settings.phone_country_code` (check `^[0-9]{1,4}$`), `normalize_phone(_tenant, _phone)`, `customers.phone_norm` (trigger `trg_customers_phone_norm`, backfilled, index `(tenant_id, phone_norm)`), `trg_tenant_settings_renormalize_phones`. `customer_for_phone(_tenant, _name, _phone)` (EXECUTE revoked from every API role) is the one find-or-create; `place_staff_order`, `attach_bill_customer`, `place_online_order`, `create_public_reservation` call it; `find_or_create_customer` is the member-checked wrapper the web's `updateOrderDetails` uses.
- RPCs `update_customer(_customer_id, _name, _phone, _email)`, `delete_customer(_customer_id)`, `merge_customers(_keep_id, _drop_id)`: `security definer`, `has_permission(tenant, 'loyalty.edit')`, audit actions `customer_update` / `customer_delete` / `customer_merge`. `update_customer` refuses a phone that normalises to another customer's (`23505`).
- RLS on `customers`: `tenant_all` dropped; `customers_select` + `customers_insert` for `authenticated`; UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER revoked from `authenticated`, all from `anon`.
- Web: `app/(app)/loyalty/actions.ts` (`updateCustomer`, `deleteCustomer`, `mergeCustomers`), `components/loyalty-manager.tsx` (row menu + three dialogs, held by id), `phoneCountryCode` through `components/settings/general-tab.tsx` and `updateSettings`. Types regenerated.
- Verified on the live project as the owner inside a rolled-back transaction, and `tsc`, `eslint`, `check:rsc` clean.

</details>

### Added (previous)
- **Owners can set a staff member's password.** Staff forget passwords and many never check email, so the reset link doesn't help mid-shift. On **Users & Roles → Staff**, the owner now has a **Set password** button on each member: type a new one or tap **Generate one** (easy to read out — no 0/O or 1/l), copy it, and hand it over in person. Their old password stops working straight away. Nothing is emailed.
- **Create a login for someone who was invited but never signed up.** Invited rows get **Create login** instead: the owner picks the password, the account is made ready to use (no email confirmation), and the person joins the team as active — they can sign in on the spot with no approval step.
- Every password set or login created is written to the audit log (who did it, for whom — never the password).

### Security
- **Owner only**, not anyone with "Edit staff": a custom role can't hand this out. It refuses **other owners**, **yourself**, **platform admins**, and anyone who **also works at another restaurant** — otherwise an owner could add a stranger's existing account by email and then take it over. Those people reset their own password by email.

### Known gaps
- There's still no "change my password" on the profile page, so staff can't swap the owner's password for their own yet.
- Needs `SUPABASE_SERVICE_ROLE_KEY` set on the deployment (already used by the payment webhook). Without it, the buttons answer "isn't configured on this server".

<details><summary>Technical</summary>

- Migration `20260926140000_member_password_admin.sql`: `assert_can_set_member_password(_tenant, _user_id) → text` (email) and `assert_can_create_invite_login(_tenant, _email) → staff_invites`. Both `security definer`, `stable`, run under the caller's JWT; EXECUTE revoked from `public, anon`, granted to `authenticated`. Checks `has_tenant_role(_tenant,'owner')`, not `has_permission('staff.edit')` — deliberate exception to [team gating on permission keys].
- Server actions `setMemberPassword` / `createInviteLogin` in `app/(app)/team/actions.ts` call the gate RPC first, then the new service-role client `lib/supabase/admin.ts` (`auth.admin.updateUserById` / `auth.admin.createUser({ email_confirm: true })`). Invite path upserts `user_tenants` as `active` and deletes the invite; if the membership insert fails, the new auth user is deleted so no orphan login is left.
- Password rule: 8–72 chars, letters + digits (72 = bcrypt limit). New audit action `password_reset` (`metadata.event` = `set_password` | `create_login`), amber pill in `lib/audit-constants.ts`.
- UI: `components/team/password-dialog.tsx`, shown in the Staff table when `tenant.role === 'owner'` and the row isn't an owner or the viewer.
- Verified guards over `execute_sql` on the live tenant: owner → kitchen/manager pass; owner → self, owner → co-owner, manager → kitchen, kitchen → manager, owner → non-member, missing invite all refused. `tsc`, `eslint`, `npm run build` clean.

</details>

---

### Changed
- **Mobile: a Bill-requested table opens the order screen, with a Generate bill / Finish the bill button.** App-only; brings the phone in line with the web order modal. See `../extrahelper_flutter/CHANGELOG.md` [Unreleased].

## [1.0.15] — 2026-09-26 · Expenses, order alerts, and the work since 1.0.14

Everything pushed to `main` since 1.0.14. Most of August and early September shipped without changelog entries; those items are gathered here in brief, with commit hashes, so the record is complete.

### Added
- **Daily expenses — the paper daily book, in the app.** A new **Expenses** page (sidebar, Operations) where anyone on staff logs what they spent for the restaurant: the amount, a category tapped from chips (Groceries, Vegetables & Meat, Gas / Fuel, Transport / Ride, Utilities, Staff food, Repairs, Other), a few words ("Rice 5kg", "Pathao for dishwasher"), and where the money came from: **Cash**, **Online / eSewa**, or **Owner's pocket**. Waiters and kitchen staff see only what they logged; owners, managers and cashiers see everyone's. A mistake is **voided with a reason** and stays visible, crossed out, rather than disappearing.
- **Receipt photos.** Snap or upload the bill when you log an expense, or attach, replace or remove it later from the expense's menu. Photos are private to the restaurant: only the person who logged it and those who can see all expenses can open them. The photo also shows on Day close.
- **The night count on Day close.** A new **Cash book** card works out what you *should* have in hand — cash taken in sales, minus cash refunds, minus cash expenses — and the same for online. You type what you counted ("cash left 100, online 1000") and it shows **Balanced**, **Short** or **Over** with the amount. You can recount a closed day. Day close also lists the day's expenses by item and category, and both are in the CSV export.
- **Expenses in Reports.** A new **Expenses** tab for any range (today, last 7 days, last 30 days, year, custom). It shows total spend compared with the previous period (going up is marked as the bad direction), revenue, **net after expenses**, expenses as a share of revenue, the split by where the money came from, and breakdowns by category and by day. Each day links to that day's expenses.
- **Your own categories.** Owners and managers can add, rename, retire and restore expense categories. Retiring one keeps it on past entries.
- **Hear about every step of an order, not just its arrival.** The bell in the header used to light up only when a new order came in. It now follows each order through the whole service — **new order, preparing, ready to serve, served, billed, paid**, and cancelled — so the floor knows a dish is up without walking to the pass, and the till knows a table has paid. Each update pops up as it happens ("Ready to serve — Table A2", with the amount when there is one) and has a **View** button that opens the order or the bill. You are never alerted about something you did yourself.
- **Unread you can trust.** The bell shows how many updates you haven't seen, counted by the database so the number stays right beyond the 20 it lists. **Mark all read** clears it, and so does tapping any update; just opening the bell doesn't. Someone signing in for the first time sees the last 24 hours as unread, not every order the restaurant has ever taken.
- **The Notifications page matches the bell.** The Orders tab is now **Updates**: the last 100 order updates, live, with unread ones in bold and marked with a dot, an "N unread" line and its own **Mark all read**. Marking read on the page clears the bell straight away, and the other way round.
- The bell appears for anyone whose role can see notifications, including custom roles, instead of a fixed list of roles. Kitchen and store-room roles don't get it. On phones the bell is now a full-size tap target.
- **Day close (Z-report).** One page for a business day: sales, payments, cash, top items and every order of the day, each order opening in full. The POS shows a running summary for the day, and Reports gains a per-day sales table. (f74dbd7, b7ef412, e820307)
- **Add to a bill that hasn't been paid,** see every unpaid bill in one place, and **leave a bill on a regular customer's tab.** (a0a8435, f1efef6)
- **eSewa, FonePay and bank transfer at the till** as payment methods of their own. (a06cee9)
- **Take an order from any screen,** and the POS has a **Completed orders** tab. (1257877, 09e4a49)
- **Cash drawer movements.** Record cash taken out or put in during a shift, have a manager review it, and the drawer's expected cash now subtracts payouts and cash refunds. (33e3ce1, 462911c, 9dd59d7, 9468fcf)
- **Purchasing, rebuilt.** Quick purchase, paying suppliers and what you still owe them, archiving suppliers, the full purchase-order lifecycle, correcting a received order, and voiding a payment. (da280ca, 6f09042, 8802e86)
- **QR guest menu rebuilt** with dish photos, search and sizes. **Reservations host board rebuilt.** (0ee2b57, a4db5af)
- **Menu variants can be edited and reordered.** Inventory units are now a managed list instead of free text. (365bdb3, f2d4495)
- **Owners can edit what the built-in roles may do** (Waiter, Cashier and the rest). (66e5e53)
- **Delete your own account** from the profile page. (e61d7f1, 1288a93)
- **Printing:** the slip carries the logo and payment QR, the printed invoice matches the one on screen, and the bill and the receipt are two separate documents. (c7b90b8, 042f90a, fbbf560)
- The notifications bell opens a quick view instead of leaving the page. (8970d18)

### Changed
- **The cash drawer is now optional, and off by default.** Most small restaurants never open a shift drawer, so **Settings → General → Use the cash drawer** turns it on only for those who do. When it's off, the Cash Drawer page is hidden and Day close uses the simple night count above. It was left on for the one restaurant that had already been using it. With the drawer on, a cash expense logged while your drawer is open also comes out of that drawer automatically.
- **Confirming an order sends it to the kitchen.** The new-order screen had two buttons — *Confirm & fire* and *Confirm only* — and *Confirm only* left the order sitting where no kitchen screen or printer could see it. There is now one button: confirm an order and the tickets go out. Orders taken offline fire by themselves the moment the connection is back, instead of waiting for someone to remember them. Holding a course back is still done from the order itself, by adding the later dishes when you want them cooked.
- **Pages switch instantly.** Moving between pages no longer freezes and then jumps: a loading outline shows straight away, and each request reads your account and restaurant once instead of several times. (d04b6f8, 9b6da72, 94f2be4)
- Picking where an order goes (a table, takeaway) now opens the dish list straight away. (675e95d)

### Security
- **Adding an off-menu item is now enforced by the database, not by the page.** "Something off the menu" is the one place in ExtraHelper where a price is typed rather than looked up, and until now the check that you were allowed to do it lived only in the web app's own code. Anyone able to sign in to a restaurant could have written the same line another way — at a price of their choosing, and with nothing in the manager log to show for it. The rule now lives in the database: it re-checks your role and your permission, refuses an order that has already been billed or closed, caps the price, and records the amount in the manager log in the same step as the line. Nothing changes on screen. The mobile app uses the same rule, so both apps behave identically.
- **Menu editing, purchasing writes and stock movements are enforced by the database,** not only by the page, so they can't be done another way. (0aef790, 8802e86, 00121cf)
- **Team screens are gated on permissions, and every database function was checked for who may call it.** Several were left callable by any signed-in user and are now locked down. (1288a93)

### Fixed
- **The kitchen screen no longer keeps tickets from tables that already paid and left.** A ticket only ever left the board when a cook bumped it, so any ticket that was missed stayed there — through billing, through payment, overnight, indefinitely. Cooks learned to ignore the bottom of the screen, which is the worst thing a kitchen screen can teach. Settling an order now clears its tickets automatically: paying or cancelling clears all of them, and printing the bill clears the ones that were already on the screen at that moment. **A round ordered after the bill has gone out still shows up** — it is real food someone has to cook, and the guest is being charged for it. Leaving a bill on a customer's tab clears the tickets too, since the guest has gone. One consequence worth knowing: if you print the bill while a dish is still cooking, that ticket goes grey straight away. It stays in the *Completed orders* strip for 20 minutes, where it can be pulled back onto the board.
- **QR orders reach the kitchen.** A guest's order was saved but never ticketed; two of the first three ever placed had no kitchen ticket. Changing a discount also no longer stacks on the first. Two other ordering and billing actions the floor relied on are no longer refused. (dd73411)
- Printed pages are sized to the paper roll, not to A4. (5455022)
- A USB printer on macOS says what to do instead of failing silently. (f2c31f7)
- `/receipt` matches the printed slip. (b1fa45c)
- The dish grid no longer pushes the cart off the new-order popup, and dish photos no longer flicker when switching category. (a0d4050, a660f47)
- Purchasing no longer shows stale rows after a save. (da74157)
- API routes are no longer redirected to the login page. (4ce43c4)

<details><summary>Technical — order notifications</summary>

Migrations `20260926120000_order_notifications.sql`, `20260926130000_order_notifications_hardening.sql`.

- **Model.** `public.notifications` (tenant, kind, order/bill, order type, table label, amount, title, body, `actor_id`, `created_at`) written only by SECURITY DEFINER triggers; `notification_reads(user_id, tenant_id, last_read_at)` is a per-user cursor rather than a row per recipient, so a status change is one insert however many staff there are. `mark_notifications_read(_tenant)` returns the server timestamp. Select RLS is `has_permission(tenant,'notifications.view')` (+ platform admin); no client write policy. Added to `supabase_realtime`.
- **Triggers.** `trg_orders_notify_insert` (`WHEN new.status = 'placed'` — QR/online) and `trg_orders_notify_update` (`WHEN old.status is distinct from new.status`), so the repeat `set status='closed'` every checkout issues on each order of a bill never enters the function. "New order" is `draft → placed|in_kitchen` (staff orders fire straight to the kitchen); `placed → in_kitchen` is not re-announced, and `split_order_items`' direct `in_kitchen` insert is not a new order. `trg_bills_notify` fires once per bill on `→ paid` (a refund-then-repay does not announce twice). Bodies swallow errors with a warning: a notification is never worth failing an order write. Partial indexes on `order_id` / `bill_id` for the cascades; `pg_cron` job `prune_notifications` deletes rows older than 30 days nightly.
- **Bell** (`components/notification-bell.tsx`). Unread = `created_at > max(cursor, now − 24h)` and `actor_id` not you; one rule (`isUnread` in `lib/notification-constants.ts`) for the badge, the bold rows and the toast. Refetch is latest-wins (request id bumped by `markAllRead` and effect cleanup). The insert handler is a `useEffectEvent`, so the channel no longer depends on `perms` — a fresh `Set` after every `router.refresh()` had been tearing it down and rejoining after each POS order. After the first (history-only) load, a refetch toasts the unread rows it is first to see, so a row the 45s poll or a rejoin catch-up found before Realtime delivered it still announces.
- **Page** (`components/notification-tabs.tsx`). Same cursor rule, latest-wins refetch, catch-up on every `SUBSCRIBED` (including the first). Bell and page share read state through a window event (`lib/notification-read-sync.ts`).
- **Wiring.** The header sits outside the sidebar's `PermissionProvider`; the layout passes the un-awaited, request-cached `getMyPermissions` promise and the user id to `SiteHeader`, and the bell unwraps it with `use()` under its own Suspense boundary.

</details>

<details><summary>Technical — daily expenses, receipts, night count</summary>

Migrations `20260926090000_daily_expenses.sql`, `20260926093000_expenses_day_rpc.sql`, `20260926100000_expense_receipts_and_range_report.sql` (applied via MCP).

- **Tables.** `expense_categories` (per tenant, unique `lower(name)`, `archived_at`; seeded for every tenant + `trg_seed_default_expense_categories` on new tenants), `expenses` (`business_date`, `amount_cents`, `note`, `paid_from` enum `cash|online|owner`, `receipt_path`, `cash_movement_id`, `client_key` unique per tenant, void columns), `day_closings` (PK `(tenant_id, business_date)`, upsert). RLS is select-only; expenses rows need `created_by = auth.uid()` or `expenses.view`.
- **Permissions.** `expenses.create` (all base roles), `expenses.view` (+cashier), `expenses.manage` (owner/manager). `default_role_permissions` updated and system roles backfilled.
- **RPCs.** `record_expense` (idempotent on `_client_key`; backdating needs `.manage`; drawer mode inserts a linked auto-approved `cash_movements` payout), `update_expense` / `void_expense` (the logger on the same business day, or `.manage`; a linked payout follows while its session is open), `upsert_expense_category`, `archive_expense_category`, `close_day` (`reports.view`), `expenses_day` (mobile read, resolves today server-side), `set_expense_receipt` (validates the path sits under `{tenant}/{expense}/`, the object exists, and the caller may change it; returns the old path for cleanup), `report_expenses(_tenant, _from, _to)` (a business day counts when its start instant is in the window).
- **Storage.** Private bucket `expense-receipts` (5 MB, images only). Insert/delete policy: `may_touch_expense_receipt(name)`. Select: `may_read_expense_receipt(name)`. Pages sign URLs for 1 hour.
- **Report.** `daily_report_build` renamed to `daily_report_core` and wrapped; adds `expenses`, `cash_book` and `cash_drawer_enabled`. `points` is excluded from online.
- **Setting.** `tenant_settings.cash_drawer_enabled` (default false; true where `cash_sessions` existed). `ActiveTenant.cashDrawerEnabled` gates the sidebar and `/cash`.
- **Web.** `/expenses` (`components/expenses/*`), `components/reports/cash-book.tsx`, `components/reports/expenses-tab.tsx`. `StatTiles` gains `lowerIsBetter`. `DayPicker` gains `basePath`.

</details>
---

## [1.0.14] — 2026-08-01

### Added
- **Printer setup, rebuilt.** Settings → Printers now shows how many printers your plan allows, whether direct printing is connected, and which way jobs are being sent. You choose exactly what each printer prints on its own — KOT, BOT, Full KOT, order slips, bills — with a copy count for each. USB printers can be scanned for and added by vendor and product ID; 76mm impact paper is supported alongside 58mm and 80mm; each printer has its own cut and cash-drawer setting.
- **Printing without a browser open.** Tickets and receipts are queued the moment they are created, so an order that arrives from the QR menu or the online store at two in the morning still reaches the kitchen. Cloud mode runs a small agent on a machine in the restaurant; Local mode keeps driving the printers from whichever screen is open.
- **Nepali on the ticket.** A printer can be set to Image, which draws the whole ticket instead of sending characters — so dish names in Devanagari, or any other script, print properly instead of as question marks.
- **A print queue you can see.** Anything waiting, printing or failed stays on the Printers screen with a Try again button, rather than vanishing with a toast.
- **Test all printers**, and a guided **Direct printing** setup: numbered steps, a downloadable `override.crt` with the folder for your operating system highlighted and a copy button, and a live connection status. Install QZ Tray with the window open and the step ticks itself green — no reloading the page to find out whether it worked.
- Kitchen stations are now marked Kitchen or Bar, and a bar station prints a BOT.
- The order slip names the waiter who took the order.

### Fixed
- Two open POS tabs no longer print the same ticket twice.
- "Print order slip" prints an actual order slip — an itemised copy with prices — rather than re-printing the kitchen tickets.
- A failed print no longer tried to open a browser tab by itself, which browsers blocked as a popup, leaving nothing printed and nothing on screen.
- A dish voided after its ticket was queued is no longer cooked — the ticket is built when it prints, not when it was asked for.
- A ticket that failed and was sent again no longer says REPRINT. It said so on paper the kitchen had never seen, which reads as "this food is already on".
- Re-printing a bar ticket by hand prints a BOT, not a KOT.
- Re-printing by hand now respects the copy count and the branch the printer belongs to, the same way automatic printing does.
- The test page's width ruler is drawn for the printer's own paper width. On a 58mm printer it was drawn at 80mm — the one thing on the page whose job is to prove the width.
- The setup dialog said "install it, then reload this page". It now retries the connection itself while it's open, and offers a Check now button.
- Adding a System printer offered an empty text box and a Scan button that did nothing, with no hint why. Scanning needs QZ Tray — a browser cannot list the computer's printers on its own — and the form now says so next to the control, offers Scan as the primary path when the agent is there, and keeps typing the name as a clearly-labelled fallback.
- Choosing a USB or System printer while Cloud mode is on now warns that the agent drives network printers only, instead of letting you save one that can never print.

### Security
- Adding, re-pointing or deleting a printer now requires the settings permission in the database. The rule previously lived only in the app, so any signed-in member of the restaurant could change printers through the API.
- Printers can be tied to a branch, so a two-branch restaurant no longer prints one branch's tickets at the other.

<details><summary>Technical</summary>

Migrations `20260731160000_printing_v2_enums.sql`, `20260731160100_printing_v2.sql`, `20260731170000_printing_v2_guards.sql`. Docs: `docs/printing.md`.

- **Model.** `printers.role` / `is_default` / `uq_printer_default` dropped for `printer_documents(printer_id, doc, copies)` — assigning a document *is* the auto-print switch, and several printers may carry the same one. New `print_doc` enum (`kot · bot · full_kot · order_slip · bill · test`), `kitchen_stations.kind`, `printer_render_mode`, `usb` connection. Station routing still wins for kot/bot; the assignment is the fallback.
- **Queue.** `print_jobs` became work rather than a log: enqueue triggers on `kots` insert and bill→paid, so auto-print covers POS, QR, online, Flutter and offline replay without any client knowing printing exists. Rows carry a reference and **no payload** — the claimer asks the server to render, so an amended ticket prints amended. `claim_print_jobs` uses `select … for update skip locked` plus a 60s stale-claim requeue; `unique(tenant_id, idempotency_key)` on `<doc>:<ref>:<printer>` (reprints pass null). Added to the realtime publication with `replica identity full`.
- **Security.** Select-only RLS on `printers` / `printer_documents` / `print_jobs`; all writes through `settings.edit`-gated SECURITY DEFINER RPCs with full signatures on every revoke/grant. `printers.branch_id` existed since 1.0.11 but was never written or filtered. `tenant_limit(_tenant,_key)` shipped without a membership check and was fixed the same day — DEFINER meant any user could read another tenant's plan ceiling; found by sweeping `prosrc`, not by reading the repo. The queue functions gated on bare `current_tenant_ids()` while the rest of the module gates on `has_permission` (which carries an `is_platform_admin()` escape, as does every policy in the schema), so an admin impersonating a restaurant could configure its printers but got 42501 on Test print; escapes aligned in `20260731170000`. Isolation re-verified after the change as a real non-admin member under a simulated JWT: cross-tenant `save_printer` / `enqueue_print_job` / `claim_print_jobs` all 42501, cross-tenant `tenant_limit` null.
- **Rendering.** `lib/print/docs.ts` is a document model consumed by both the ESC/POS renderer and the client canvas rasteriser, so they cannot drift; `lib/print/job-render.ts` takes a Supabase client so the server action and `/api/print/render` share one path. Image mode rasterises in the browser and encodes `GS v 0` bit-image bands by hand: QZ's `{type:'pixel', format:'html'}` needs an OS printer driver and cannot reach a network socket, and `qz.usb.sendData` takes bytes only, so QZ's own image converter was unusable on both of the paths that matter. `columnsFor(76) = 40`, not 42 — the carriage cannot reach the last two columns; and the raster widths are all multiples of 8, since a bit-image row is sent as whole bytes and 420 made the printer draw a wider row than the canvas the layout was measured against.
- **Cloud mode** (`tools/print-agent/`) answers the PRD §9 open question. It signs in as an ordinary staff user — no service role, no shared secret — and RLS scopes it. Boundary: network printers in text mode; USB, system and image mode need a browser, and it fails those jobs with a sentence saying so.
- Verified: ~600 byte-level assertions across 58/76/80mm × 6 documents (line width at the magnification in force, cut last, TOTAL flush to the edge, drawer/cut only when configured, Devanagari → `?` with no control bytes) and a DB suite in rolled-back transactions (enqueue counts, copies, full-KOT-once-per-order, bill fires once on settle, unauthenticated `save_printer` refused with 42501, delete unroutes stations). Applied to prod with 0 printers and 0 jobs existing, so the model change carried no data risk.
</details>

---

## [1.0.13] — 2026-07-31

### Changed
- The dashboard now builds its numbers on the server, in your restaurant's timezone, so the same figures can be shown on the phone app.

### Fixed
- Blank Par level on an inventory item no longer crashes the save.

### Security
- Revenue, low stock and recent payments on the dashboard are now visible only to people whose role includes report access. Everyone else sees a clear "no access to reports" card instead.
- The sales report now checks report access before returning the headline revenue figure — it was the one report that never got the check.
- Stock adjustments, waste write-offs and stock-count entries are now permission-checked in the database and written to the audit log, so who moved stock is recorded.

### Added
- Barcode field on inventory items, unique per restaurant, so a scanner has something to match against.

<details><summary>Technical</summary>

`94817c0`, merge `047ef45`.

- New `dashboard_summary` RPC — tenant-timezone bucketing, gated on `reports.view`; ~90 lines of query + bucketing deleted from `app/(app)/page.tsx`. Bucketing moved to SQL because `package:intl` has no IANA timezone DB and Dart-side bucketing would fork the definition of "today".
- `report_sales`: added the `reports.view` guard, revoked `public`/`anon` EXECUTE (the original migration granted to `authenticated` and never revoked, so `public` held it by default).
- `adjust_inventory`: previously SECURITY INVOKER with *no* authorization at all. Now gated on `inventory.edit` and audited; tenant is read *before* the update so a SECURITY DEFINER `update … returning tenant_id` can't write another restaurant's row and ask afterwards.
- New `set_stock_count_actual` RPC replaces a direct `stock_count_items` write; audit row on count post; `inventory_items.barcode` (unique per tenant where set).
- Verified against the live dev project as an impersonated non-platform-admin owner: cross-tenant write refused, posted count refuses further edits, barcode uniqueness holds per tenant.
</details>

---

## [1.0.12] — 2026-07-27

### Changed
- Adding an item to an existing order now runs through one shared server-side pricing path, so the till and the kitchen ticket can no longer disagree on price.
- Adding an add-on to a live order now fails loudly if the dish is 86'd, instead of quietly dropping the line.

### Fixed
- A table can no longer be marked free while it still has a live order — that used to hide the order from the board while the kitchen was still cooking it.

### Security
- Marking an item 86'd and changing table state are now role-checked in the database. Those checks used to live in the app only, so any member could do either straight through the API.
- Both actions now write an audit log row; the raw column updates never did.

<details><summary>Technical</summary>

`552cfd3`, `36837ae`, `d11db23`.

- `amend_order_add_item` (`20260727090000`) is now the single implementation; `addItem()` is a ~15-line wrapper over it (was ~95). Fixes three defects by construction: two-round-trip non-atomicity between `order_items` and `order_item_modifiers`, a missing order-tenant check under SECURITY DEFINER, and duplicated modifier-link validation. Deliberate divergence: create *skips* an 86'd line (so a queued offline order isn't rejected wholesale), amend *raises*.
- `set_item_86` (owner/manager/kitchen) and `set_table_state` (owner/manager/receptionist/waiter/cashier) mirror the previous role sets exactly and audit; `set_table_state` refuses to free a table with a live order.
- Cent-parity verified across both order paths; negative cases each rejected for the right reason; EXECUTE granted to `authenticated` only.
- Flutter toolchain unblocked (Flutter 3.38.7, Xcode 26.2 + CocoaPods 1.17.0, Android SDK 36.1.0); bundle id fixed at `com.extrahelper.app`.
</details>

---

## [1.0.11] — 2026-07-26

### Added
- **Silent receipt and ticket printing.** Tickets now print straight to the station's printer through a local print agent instead of opening a browser tab per ticket. Printer registry in Settings → Printers (connection, paper width 58/80mm, role, default), station → printer routing on the menu Stations tab, and a print-job log with status and reprint.
- **Per-dish kitchen status.** A cook can mark one dish of a ticket ready instead of bumping the whole ticket; the ticket turns ready when every line is. Plus an all-day dish rail so the pass can batch.
- **Full-screen checkout.** Tips, extra charges (delivery and the like), round-off, line refunds and a live invoice preview beside the working area.
- Typed confirmation on every destructive owner action — retype the restaurant name (or the new owner's email for a transfer) before the button unlocks.
- A scheduled-deletion banner now shows on every staff page, with cancel for the owner. It used to be visible only inside the Settings danger tab.

### Fixed
- A discount applied after a tip no longer wipes the tip. A bill can reach zero but never go negative.
- POS tab counts and KDS status counts rendered blank (white text on a light pill) — fixed, along with six other status badges with the same latent bug.
- Fullscreen KDS hid its own dialogs and toasts; dialogs now appear over the fullscreen board.
- Tables now draw as a top-down glyph — surface plus one seat per cover, solid when seated, hollow when free — and look the same on the tables board and the destination picker. Selected chips carry a check icon rather than relying on colour alone.

<details><summary>Technical</summary>

`3c8567c`, `e352ddc`, `bf6c298`, `d784c9a`, `0d7f6c4`, `4095b97`, merge `bfe272a`.

- `lib/print`: ESC/POS encoder + KOT/bill/receipt templates + dispatch, behind an adapter. QZ Tray as local agent; `/api/qz/cert` + `/api/qz/sign` sign server-side so the private key never reaches the browser. New `printers` registry table and print-job log; `usePrint()`; `/kot/[kotId]` renders at the station printer's real paper width; browser print retained as fallback.
- `kot_item_status` migration: per-line status + timestamps, ticket status derived from its lines. `components/kds/ticket-card.tsx`, `dish-rail.tsx`; `KOT_STATUS_META` centralises label/icon/style/hint/action (every status pairs colour with an icon — grayscale-safe).
- `checkout_extras` migration: `bills.tip_cents` / `rounding_cents` / `note` + `bill_charges` table. Hand-rolled totals in `apply_bill_discount` / `apply_coupon` collapsed onto `recompute_bill` as the single source of truth. `amountInWords()` in `lib/format`, SSR-stable, uses the tenant's currency code.
- Danger-zone actions routed through one `ConfirmPhraseDialog`; `getActiveTenant` now carries `deletion_scheduled_at`.
- Badge fix: overrides that set `bg-muted`/`bg-background` without a matching foreground. Fullscreen fix: fullscreen the document element (portals render to `document.body`) + local-state z-40 overlay.
- `pnpm-lock.yaml` synced with the `qz-tray` dependency — a clean `pnpm install --frozen-lockfile` would have failed.
</details>

---

## [1.0.10] — 2026-07-20

### Added
- **Recipe editor.** Every ingredient for a dish in one panel with units, live plate cost and food-cost %, replacing the one-ingredient-per-submit form. A coverage view flags dishes that sell but deduct nothing, and add-ons can carry their own ingredients.
- **Purchasing from low stock.** One click drafts a purchase order per supplier for everything below reorder level, ordered up to par, skipping items already on an open PO.
- Waste quick-log and per-item usage history.
- Menu food-cost report.
- **Owner-only Dangerous Area** in Settings: selective reset by domain (or reset everything), ownership transfer to an active member, and delete-with-7-day-grace that can be cancelled. Resource-usage card shows counts against plan limits.
- Breadcrumb header on deep pages, linking back to the section list.
- Customer picker on POS is now type-ahead search — it used to cap out at 200 customers.
- Veg marker now reaches guests on the QR menu and the online storefront.

### Fixed
- Stock deduction now accounts for variants (a Half portion deducts half) and add-on ingredients, aggregated to one movement per ingredient.
- Voiding a line restores exactly what the sale took, even if the recipe changed since — it reverses the recorded movements rather than recomputing.
- Recalling a ticket no longer deducts stock a second time.
- An add-on can no longer be priced onto a dish it isn't linked to ("extra cheese" on a beer); the whole line is rejected rather than the stray add-on silently dropped.
- Redeeming points by phone no longer reassigns a bill that already has a customer.
- Blank Par level stored 0 instead of crashing.

### Security
- Off-menu custom-priced lines are now audited on both the create and amend paths.

<details><summary>Technical</summary>

`5aa069d`, `02888f7`, `473827d`, `b28d4f2`.

- `20260720120000_dangerous_area.sql`: `tenants.deletion_scheduled_at`, extended plan-limit jsonb, owner-only SECURITY DEFINER RPCs `reset_tenant` / `transfer_tenant_ownership` / `request_tenant_deletion` / `cancel_tenant_deletion`, cron-only `purge_scheduled_tenants` (daily pg_cron). Each re-checks `has_tenant_role(_tenant,'owner')`; execute revoked from public/anon.
- `item_variants.recipe_scale` + `modifier_ingredients` mini-BOM; `trg_deduct_stock` deducts base recipe × variant scale + modifier BOM; deduct-once-ever guard; `block_negative_stock` extended to the scaled path. `void_order_item` negates recorded sale movements (drift-proof).
- `report_dish_food_cost` RPC; `create_draft_po_from_reorder` + `inventory_items.supplier_id`; `par_level` NOT NULL.
- Modifier↔item link validated in both `addItem` and `place_staff_order`; `searchCustomers` server action + `CustomerPicker`; `qr_menu` / `storefront_menu` emit `is_veg`.
- Verified in rolled-back DB tests: deduct/void parity to the unit for base, variant, modifier and shared-ingredient cases.
</details>

---

## [1.0.9] — 2026-07-18

### Added
- **POS is now one screen** with three tabs — Orders, Table, KOT — so a cashier works the floor without leaving the page. The tab is in the URL, so refresh and deep links land where you left off.
- KOT tab for the cashier: status dropdown, print with a printed badge, Completed and Split-by-type toggles, live updates.
- Quick actions on an order card — big total, Add, Print slip, Checkout, and a menu with Pin/Unpin and Clear order. Pinned orders sort first.
- **Confirm & fire** places and fires an order in one tap; **Confirm only** holds it for coursing.
- Veg / non-veg marker on menu items — unmarked stays a real, distinct state.

### Changed
- Cancelling from the KOT tab is a proper audited line void: reason required, manager-gated, stock restored, and it's blocked once the order is billed.

<details><summary>Technical</summary>

`acb0751`, `6d4b1e7`, `7ae50ff`.

- Tab state URL-synced via `history.replaceState` (no server round-trip per tap); shared `KOT_CARD_SELECT`, `loadPosData` pulls kots, `table_id` on order cards, shared `orderTypeLabel`, `bumpKot` revalidates `/pos`; KOT tab has its own Realtime channel.
- `menu_items.is_veg` (nullable), POS order-flow + `list_order_staff` migrations, regenerated `database.types.ts`.
- `cancel_order` RPC (manager-gated, voids lines → restores stock, audited) + `orders.pinned_at`; new actions `cancelOrder`, `pinOrder`, `listOrderKotIds`; `lib/format` helpers.
</details>

---

## [1.0.8] — 2026-07-14 → 2026-07-15

### Added
- Restaurant name is now editable in Settings (owner only) — it used to be set once at onboarding with no way to change it.
- Menu and Inventory rebuilt as tabbed, card-based screens: Menu (Items · Categories · Add-ons · Combos · Stations) with search and filters, Inventory (Stock · Recipes · Stock counts) with clickable stat cards and inline quick-adjust. Jargon like par, UoM, BOM, oversold and variance is explained inline.
- POS goes photo-first: dish tiles show the photo (with an initials placeholder when there's none), a count badge when the dish is in the order, menu search, and one-tap destination chips.
- The design system is now written down (`.impeccable.md` + CLAUDE.md rules): bold high-contrast for staff mid-service, WCAG AA, keyboard, reduced motion, and the shared colour vocabulary.

### Changed
- New theme (base-nova / mauve) across the whole app.
- Admin screens — Settings, Reports, Cash, Tables, Team — restructured to one consistent frame with labelled fields, tabular figures on money and semantic colour tokens.
- Refunds now confirm with the amount and a reason instead of firing on one click of a small red button.
- Kitchen ticket age is stated in minutes with an icon, not communicated by border colour alone (which a colourblind cook couldn't read).
- Raw status words like `in_kitchen`, `preparing` and `open` no longer reach staff — they show as proper labels.

### Fixed
- Two restaurants with the same name were indistinguishable in the switcher; each entry now shows its unique @slug.
- Every slide-over panel in the app rendered at a fixed narrow width regardless of what it asked for.
- Dropdowns keyed by id showed raw UUIDs and internal values ("sandbox" instead of "Sandbox (test)").
- Menu-item photo and logo uploads were rejected by the framework before they ran, with no error shown.
- Edits inside the item editor — variants, add-ons, station routes, availability — appeared to do nothing until you closed and reopened the panel. They had saved; only the view was stuck.
- On the tables board, a colleague touching any table wiped your in-progress split selection.
- A rejected table delete left the row on screen with no explanation.
- Cash variance painted short and over the same red; now Balanced / Short / Over with signs, and shift reports name the cashier.
- Team: destructive actions (delete role, remove member, cancel invite) were unconfirmed one-click; add-member defaulted to whatever role sorted first and said "Saved." whether it attached an account or parked an invite.
- Generating a bill failed silently and looked like a broken button.

<details><summary>Technical</summary>

`7942ac5`, `d4ca04c`, `72cb1c9`, `58a02b3`, `d589bb1`, `8cd2a01`, `3d9f23f`, `904dc6c`, `01e7b38`.

- Sheet width became a `size` prop (sm|md|lg|xl|half) — the hardcoded `data-[side=right]:sm:max-w-sm` survived tailwind-merge and beat call-site widths on specificity. base-ui `Select` wrapper derives its `items` map from `SelectItem` children. Server Action body limit raised to 6mb (default 1MB < the 5MB/3MB upload validation).
- `menu-manager` (1,133 lines) split into `components/menu/`; `inventory-manager` into `components/inventory/`; five monolithic admin components split into per-surface directories.
- Item editor holds the open item by **id**, derived from the live list, so revalidation flows through.
- `TableActionsPanel` / `DraggableTable` hoisted to module scope — defined inside their parent, every render created a new component type and remounted the subtree.
- shadcn primitives regenerated under base-nova/mauve; `tzOffsetMs` exported and deduplicated; alert-dialog + textarea primitives added; Suspense per reports tab.
- Order/KDS labels and tones moved to `lib/order-constants.ts` and `lib/kds-constants.ts`.
</details>

---

## [1.0.7] — 2026-07-13

### Added
- **User profiles** — display name, unique @handle and avatar, shown in the sidebar and account menu.
- **Get Started flow**: choose to create a new restaurant or join an existing one, with the profile step folded in.
- Run more than one restaurant from one account — "+ Add restaurant" in the switcher.
- **Join codes**: the Team page generates a code a new staff member can redeem; redeeming creates a pending membership an owner approves, so a leaked code grants nothing on its own.

### Security
- A logged-in user could read every other user's name, @handle and avatar. Profile reads are now limited to yourself, people who share a restaurant with you, and platform admins.

### Fixed
- Saving a profile when the profile row was missing reported "Saved" while changing nothing.
- A handle collision during signup could leave an account with no profile row at all.

<details><summary>Technical</summary>

`5d467dc`, `8061879`, `d195548`, `a2d1154`, `89b2d32`, `5da417b`.

- `profiles` table (RLS self-write) + `avatars` Storage bucket + `handle_new_user` trigger that never fails the auth transaction; existing users backfilled. `initialsFor` in a client-safe `lib/initials`.
- `provision_tenant` gains `_force_new`; `/onboarding?add=1` reachable for onboarded users; switcher renders with a single membership.
- `tenant_join_codes` + `create_join_code` / `redeem_join_code` (redeem = pending); `claim_invites` also runs on the OAuth/magic-link callback.
- `profiles_read` no longer `using(true)`; `updateProfile`/`uploadAvatar` upsert; `handle_new_user` execute locked to trigger-only per advisor.
- Advisor hygiene: scalar `auth.uid()` subselect in RLS, self-write split into insert/update/delete (removes multiple-permissive-policies on SELECT), index on `tenant_join_codes.role_id`.
</details>

---

## [1.0.6] — 2026-07-13

### Added
- **Drag-and-drop floor map** — arrange tables to match the real room; positions persist.
- Transfer an order to another table, merge two tables onto one bill, or split selected items to a new order.
- **Customers can pay themselves**: QR pay-at-table and prepay from the online storefront, with the gateway result reconciled back by webhook.
- Per-restaurant payment gateway in Settings (was hardcoded to sandbox), logo upload for receipts, and multi-branch management.
- Onboarding gains an optional tax-rules and service-charge step.
- Inventory: item category and par level, staff-meal and transfer movement types, partial goods receipt against a PO, and purchase-cost history per item.

### Fixed
- Uploading a logo and then saving Settings wiped the logo.
- Asking for a payment quote used to flip the order to "billed" and the table to "bill requested" — quoting is now read-only.

### Security
- Internal database helpers were callable by anonymous users: Postgres grants EXECUTE to PUBLIC by default, so revoking from `anon` alone left them open. Grants locked down and verified.

<details><summary>Technical</summary>

`16ac673`, `fe8ef39`, `7ce7ff8`, `4c3df0c`, `7b75719`, `db7e850`, `c166cbb`.

- dnd-kit floor map persisting `pos_x`/`pos_y`; `transfer_order` + `split_order_items` RPCs; merge composes `create_bill` + `add_order_to_bill`; `refresh_table_state`; audit actions `table_transfer` / `table_split`.
- `receive_po_partial` RPC (partial vs received); `stock_movements.unit_cost_cents` → price-history view; `tenant_settings.payment_gateway`.
- `public_bill_quote` + `public_pay_order` (anon, token/order-scoped, credit-only, overpay-clamped) over a shared `_build_bill_for_order`; `/api/webhooks/[gateway]` reconciles pending → completed/failed with the service-role key (first service-role use; secret-guarded, server-only); `public_record_pending` persists the row the webhook reconciles.
- Grants verified via `has_function_privilege` plus a create → quote → pay → idempotent-repay → cleanup smoke test.
</details>

---

## [1.0.5] — 2026-07-13

### Added
- **Menu depth**: item variants, a shared add-on library linked per item, combo builder, item photos, per-item availability schedules, and inline editing.
- Multi-station routing per item; stations can be renamed and deleted.
- **POS line depth**: variant and add-on pricing folded into the line, quantity steppers, notes, course and seat, per-line hold (held lines don't fire), and manager void.
- Order status now follows the kitchen automatically as tickets are bumped, with a Served step.
- **86 propagation**: the kitchen can mark a dish sold-out from the KDS board and it greys out on POS instantly.
- Sign in with a one-time email code or with Google.
- **One bill across several orders** — merge another fired order onto an open bill — plus a split-across-methods tender builder (cash + card + online on one bill).

### Changed
- Every table, checkbox, dropdown and button in the app normalised onto the shared component library — same look and keyboard behaviour everywhere.

<details><summary>Technical</summary>

`434298d`, `ce6ef22`, `7a588ba`, `d339661`, `814145e`, `be18e88`, `c17751c`, `bc4e1e9`.

- Waves 1–4 of the shadcn consistency pass: 13 table surfaces, checkboxes (form parity via `name` + `value='on'`), 12 files of selects (base-ui treats `value=""` as the empty state), 16 files of bespoke buttons with intent-matched variants. tsc + build clean, no behaviour change.
- New `menu-images` bucket + RLS, `item_availability` table, `order_items.is_held` (`fire_order` skips held), `order_item_modifiers`, `ORDER_FLOW`, `sync_order_status_from_kots`, `mark_order_served`, `create_bill_for_order` guards against draft/cancelled, `order_items` + `menu_items` added to the realtime publication.
- `add_order_to_bill` RPC (`recompute_bill` already aggregates linked orders); by-method tenders use deterministic idempotency keys.
- `sendEmailOtp` / `verifyEmailOtp` + `signInWithGoogle` through the existing `/auth/confirm` callback.
- MCP-applied migrations persisted as local files for waves A/C/D/E/G.
</details>

---

## [1.0.4] — 2026-07-13

### Added
- **Pay with loyalty points** at the till — capped by both the balance and what's still owed, with a configurable point value.
- Per-line discounts (manager) and **coupon codes** any cashier can apply, validated for expiry and usage limit.
- **Stock counts**: snapshot on-hand, enter counted quantities, see the variance live, then post to reconcile stock and log the movement.

### Fixed
- Item and coupon discounts used to be silently dropped when a bill recalculated; discount maths is now one shared function used by every path.

### Security
- Defence-in-depth sweep: every direct database query now names the active restaurant, so a user who belongs to several can't mix rows.
- Signup errors now say what's actually wrong (rejected domain, already registered, weak password) instead of showing raw provider text.
- Two people redeeming points or applying the same coupon at the same moment can no longer double-burn points, overpay the bill or bypass a coupon's usage limit.

<details><summary>Technical</summary>

`2d1e5d7`, `a2ea3a5`, `a4ee066`, `90b260c`, `6511830`, `6a07e8e`.

- `redeem_points_for_bill` (burn + `points` payment atomically, idempotent, gated on `payment.take`) + `attach_bill_customer` + `tenant_settings.points_value_cents` (`20260713090000`).
- `bill_discount_total()` unifies bill-level vs item-level discounts for both `apply_bill_discount` and `recompute_bill`; `apply_item_discount` (owner/manager, audited); `coupons` table + `apply_coupon` (`20260713100000`).
- `start_stock_count` / `post_stock_count` with a `posted_at` double-post guard (`20260713110000`).
- Concurrency pass (`20260713120000`): `FOR UPDATE` on bill + loyalty row, clamp to outstanding due, refuse to overwrite an order's existing customer, atomic bump-if-under-max on `used_count`, reject >100% coupons.
- `.eq("tenant_id", …)` added across menu, tables, POS and cash queries; `EMAIL_RE` + `friendlyAuthError` on signup.
</details>

---

## [1.0.3] — 2026-07-12

### Added
- **Full reporting suite** — Sales, Inventory, Staff and Customers tabs sharing one date window, with sales broken down by category, order type, hour, table and branch, plus voids, refunds and table turnover. CSV export on every table and print-to-PDF.
- Orders now record which staff member took them, so staff reports show sales, orders, tips and shift hours per person.
- **KDS station filter** — a kitchen screen remembers its own station across reboots — with all-day dish counts and recall of a ticket bumped too early.
- **Thermal KOT printing**: an 80mm ticket per station, printed automatically on fire and reprintable from the KDS board.
- **Split the bill** three ways: equal N-way, by item, or an arbitrary amount, each recorded as its own payment against the one bill.

### Fixed
- Reservation times entered on the reservations page and the public booking page were stored in the wrong timezone — 7PM could show as 12:45AM.
- Revenue and customer spend were inflated when one bill covered several orders.
- Redeemed points showed as a negative number in reports; cancelled orders are now excluded.
- Re-firing an order no longer reprints tickets that already printed.
- Splitting a bill could overpay it, and a double-click on a share could charge twice. The overpay clamp is in the payment routine itself, so it covers every payment path, not just splits.
- By-item splits left a bill a cent or two short and the order never closed; there's now a "Pay remaining" action.

### Security
- CSV exports neutralise spreadsheet formula injection.
- Every report routine now checks report permission, so the data can't be pulled by calling the API directly.

<details><summary>Technical</summary>

`880c908`, `8d59ce0`, `4ced1fb`, `93a57a7`, `d99f27d`, `05ef6fd`, `0637d6f`, `7c8efb5`.

- `20260712110000`: `report_inventory`, `report_staff` (DEFINER, owner/manager), `report_customers`, `report_sales_by_bill`, `report_sales_by_category`, `report_extras`; `orders.waiter_id` recorded by POS and `place_staff_order`. `lib/csv` + `ExportButtons`.
- `20260712120000`: `distinct on (b.id)` kills bill fan-out double-count (by-type revenue now equals the headline), `abs()` on `points_redeemed`, `reports.view` guard on every report RPC, cancelled orders excluded.
- `zonedTimeToUtc(wall, tz)` via Intl offset applied on the *input* side of both reservation actions; `storefront_menu` now returns timezone.
- `app/kot/[kotId]` with `@page` sizing, auto `window.print()`, `markKotPrinted`; `fireOrder` returns new KOT ids and re-queries scoped to `printed_at IS NULL`.
- `components/bill-split.tsx` computes shares client-side, schema-free (survives `recompute_bill`); `20260712140000` clamps `record_payment` to `least(amount, total - paid_before)` and no-ops a settled bill; deterministic per-share idempotency keys + synchronous in-flight ref.
</details>

---

## [1.0.2] — 2026-07-12

### Added
- **Notification bell** in the header with a live count of orders waiting to be acknowledged, plus a `/notifications` screen with an Orders tab and an Activity feed (managers and owners only).
- **Custom roles and permissions**: a 35-key permission catalogue, seven seeded default roles per restaurant, and a Team screen where you build your own roles with a grouped permission matrix and manage staff — add by email, approve pending members, change role, remove, cancel invite.
- Sidebar navigation is now grouped and each item is shown only to roles that can use it.

### Security
- Money operations (void, discount, refund, take payment) are permission-checked inside the database, so a custom role that denies an operation blocks it even when called directly through the API — not just hidden in the UI.
- Members whose join is still pending get no access until an owner approves them.

<details><summary>Technical</summary>

`115f180`, `3c71d35`, `589cba5`, `99642b2`, `f56184b`, `386c9ef`, `dbe503d`.

- `20260712090000`: `permissions` catalogue + per-tenant `roles` + `role_permissions` + `staff_invites`; `user_tenants.role_id` + `status`. `20260712091000`: `default_role_permissions` mirrors the old `requireRole` map, `seed_system_roles`, backfill, `provision_tenant` seeds new tenants. `20260712092000`: `has_permission` / `get_my_permissions` / `list_tenant_members` / `add_member_by_email` / `set_member_role` / `approve_member` / `remove_member` / `cancel_invite` / `claim_invites`, with last-owner guards.
- App layer: `requirePermission` + `getMyPermissions`, `PermissionProvider` + `useHasPermission`; all 17 staff pages swapped from `requireRole` to `requirePermission('<key>.view')`. Existing `app_role` RLS left unchanged as the security floor.
- `20260712100000` gates `void_order_item` / `apply_bill_discount` / `refund_payment` / `record_payment` on `has_permission`.
- `audit_logs` added to the realtime publication (`20260712080000`); bell hidden for roles that can't open `/notifications`; shared `ACTION_STYLES` in `lib/audit-constants.ts`.
</details>

---

## [1.0.1] — 2026-07-12

### Added
- **Live updates everywhere.** POS, tables and the kitchen display refresh themselves as colleagues work — no manual reload.
- **Optimistic actions**: adding a line, changing a table's state or bumping a ticket lands instantly, with a toast and rollback if the server refuses.
- **Works offline.** Orders and payments taken while the connection is down are queued on the device and replayed on reconnect without duplicating, with a header badge showing offline state and how many items are waiting. Menu and tables are cached so a warm tab can keep taking orders.
- Quick Order composer on POS — build a whole order, online or offline, in one panel.
- Installable as an app (PWA) with real icons and an offline page.
- Reports gain a custom date range and paged top-items; the dashboard gains 7/14/30/90-day windows.
- **Audited super-admin impersonation** — view a restaurant as its owner, with an amber banner and an exit button while active; every start and stop is logged.
- Automatic dunning: subscriptions past their period end move to past due, then suspend after seven days. Runs nightly, with a manual "run now" for platform admins.
- Optional per-restaurant hard block on selling below zero stock.

### Fixed
- Live updates arrived but were filtered out before reaching the browser, so screens only changed on manual refresh — the socket was never carrying the signed-in user's identity.
- Installing the app and registering the service worker were blocked by the login redirect.
- On flaky Wi-Fi, valid queued orders could be dropped; network failures no longer count against the retry limit, and a retried request reuses the same key instead of creating a second order or charging twice.

### Security
- The service worker cached signed-in pages, so on a shared tablet one user's screen could be served to the next. Authenticated pages are never cached now.
- Placing an order rejects a table that isn't yours.

<details><summary>Technical</summary>

`dc07adb`, `a0aa3bc`, `a99a7b5`, `4b2e2a9`, `8b25a30`, `3cc2e12`, `e899a53`, `0bfd3e3`, `e7a1910`, `8802260`, `c6387f3`, `23b98ba`, `c3d0750`, `8926ac4`, `b620b59`.

- Realtime root cause: `postgres_changes` on RLS tables only delivers when the socket carries the user JWT. Module-singleton browser client + `components/realtime-auth.tsx` (`setAuth` on mount, re-auth on token refresh). Per-event `router.refresh` replaced with live client state / debounced scoped refetch. `20260712010000` adds `restaurant_tables` to the publication.
- `place_staff_order` RPC with client idempotency key, deduped on `orders unique(tenant_id, idempotency_key)` (`20260712020000`); `takePayment` accepts a client key; `lib/offline/queue.ts` on localforage/IndexedDB; `OfflineSyncProvider`; `lib/offline/menu-cache.ts`; retry cap with reject-vs-retry classification; `20260712070000` rejects a foreign `table_id` and scopes the occupy update by tenant.
- `20260712030000` `report_top_items` `_limit`/`_offset`; reports range math moved to tenant tz.
- `20260712040000` `audit_logs_insert` gains an `is_platform_admin()` escape; impersonate-tenant cookie honoured only for platform admins, 4h expiry, audited.
- `20260712050000` `run_dunning()` on pg_cron daily 03:00 UTC + `trigger_dunning()`; `20260712060000` `tenant_settings.block_negative_stock` enforced in `trg_deduct_stock`.
- SW cache bumped `eh-v3`, static `/offline.html` fallback; PWA files added to `PUBLIC_EXACT` in the proxy.
</details>

---

## [1.0.0] — 2026-07-11

First working release: the whole restaurant platform, from taking an order to closing the day.

### Added
- **Foundation** — multi-restaurant from the start, with every table protected so one restaurant can never see another's data. Email/password sign-in, guided onboarding, role-based access, audit log, and a platform-admin area.
- **Service** — menu management, floors and tables, web POS, kitchen tickets fired per station, and a kitchen display that updates live.
- **Billing** — tax, service charge and discounts computed on the server, audited voids and refunds, payments, cash day-close, and printable and digital receipts.
- **Inventory** — recipes that deduct ingredients automatically on sale, low-stock alerts, suppliers, purchase orders and goods receipt. Voiding an item puts the ingredients back.
- **Reporting** — server-side aggregates, time windows, previous-period comparison, KPI dashboard and multi-branch rollup.
- **Customer channels** — QR dine-in ordering, reservations with a public booking page, an online storefront, delivery tracking, loyalty and feedback.
- **Monetisation** — plans and subscriptions, feature gating, invoices, and a pluggable payment gateway.
- **Live dashboard** on the home page: revenue today with a day-on-day change, paid orders and average, active orders and open tickets, low-stock count, a 14-day revenue chart, and lists of low stock, upcoming reservations and recent payments.
- Shared app shell with a consistent header and sidebar; per-user appearance preferences (dark mode and five text sizes) that follow you across devices with no flash on load.
- Fullscreen kitchen display, printable table QR codes, and a restaurant switcher for people who belong to more than one.
- Tax rules and receipt template (header, footer, terms) editable in Settings.
- Sign-up now says "check your email", with a resend button.
- Oversold items are flagged in red, separately from amber low stock.

### Fixed
- Selling the same ingredient from two tills at once could lose a deduction; stock now moves atomically.
- QR ordering is rate-limited and capped per line and per order.

<details><summary>Technical</summary>

`2daa9e3`, `f199a55`, `f67ed1e`, `d67736a`, `5ef85e4`, `cbaa34d`, `76839df`, `7e79edf`, `e8c5267`.

- Next.js 16 + Supabase. 45-table schema, RLS on every table (membership-based isolation), 26 migrations; milestones M0–M7 (foundation, core ops, billing, inventory, reporting, customer channels, monetisation, hardening). Home moved from `/dashboard` to `/` (auth-gated).
- `app/(app)/` route group with a shared shell (auth resolved once); `PageShell` + `PageHeader` across 16 pages; `user_preferences` table (theme + text scale, own-row RLS) mirrored to httpOnly cookies so the root layout SSR-paints with no flash.
- Dashboard is a server component, tenant-scoped, tz-aware daily buckets via Intl, recharts + shadcn `ChartContainer`.
- `20260711040000_void_restores_stock` (restore-once via a `void:<id>` tag), `_040100_adjust_inventory_atomic` (`adjust_inventory()` kills the read-modify-write race), `_040200_qr_order_limits` (20/line, 40/order, 3 orders per table per 30s), `20260711050000_realtime_kds` (publication + replica identity full; 8s poll replaced by realtime with a 30s safety poll).
- Non-negotiables honoured throughout: tenant isolation, region-configurable pricing, idempotency keys, audit trail, pluggable adapters.
</details>

---

[Unreleased]: #unreleased
