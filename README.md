# PPM Shop-Floor Tracking (ISBA 3720 · Group 2)

React (Vite) + Supabase app for **Shop-Floor Operations & Tracking**.

**MVP transaction:** release a production order → the app creates its units → take a unit through every routing step, recording each operation and every required inspection → the unit is complete and traceable to its customer.

| Screen | What it does | Writes to the database |
|---|---|---|
| **S1 Production Orders** | All orders with planned / released / completed / remaining units, search and status filter | — |
| **S2 Release Order** | Shows the locked routing, then releases the order | INSERT `production_item` (one per unit), UPDATE `production_order` |
| **S3 Item Lookup** | Find a unit by Production Item ID **or** barcode | — |
| **S4 Item Tracking** | Unit header, the one action allowed next (Start / Complete / Inspect), full history | INSERT/UPDATE `operation_activity`, INSERT `inspection` + `inspection_defect` |

All data comes from the PPM Supabase database. Nothing is hard-coded.

## 1. Set up the database (Supabase → SQL Editor)

Run in order:

| File | What it does |
|---|---|
| `supabase/01_schema.sql` | Tables from the Consensus ERD (skip if they already exist) |
| `supabase/02_seed_master_data.sql` | Group 2 Traceability Data (skip if already loaded) |
| `supabase/03_functions.sql` | **All business rules** + the functions the app calls. Safe to re-run. |
| `supabase/04_seed_reference_data.sql` | Employees and defect codes (not in the data doc). Safe to re-run. |
| `supabase/05_reset_production_floor.sql` | **One time, before the demo:** deletes test units/activities and sets all orders back to Planned. Master data is untouched. |

## 2. Run locally

```bash
npm install
cp .env.example .env.local     # paste your Project URL + anon key
npm run dev                    # http://localhost:5173
```

Only the **anon/publishable** key goes in the frontend. Never the `service_role` key, and never commit `.env.local`.

## 3. Deploy (Vercel)

1. Push to GitHub (`.env.local` is git-ignored).
2. Vercel → Import the repo → Framework **Vite**.
3. Add env vars `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` → Deploy.

## 4. Demo script (PO2-203: Rev B, 8 units, 5 of 6 steps inspected)

| # | Do this | You should see |
|---|---|---|
| 1 | Production Orders | 5 orders, all **Planned**, 0 released |
| 2 | PO2-203 → **Release** → Confirm | "8 units created (PO2-203-001 to PO2-203-008)"; status **Released** |
| 3 | Look at PO2-203's row | The Release button is gone (the database also blocks a second release) |
| 4 | Item Tracking → look up `XYZ-999` | Error, nothing saved |
| 5 | Look up `BC-PO2-203-001` (barcode) | Unit 1 of 8, Rev B, Pacific Machinery Solutions |
| 6 | Start without choosing an operator | "Choose an operator before starting." |
| 7 | Start step 10 (Ana Lopez) → Complete | Status **Awaiting inspection**; order now **In Progress** |
| 8 | Inspector Priya Shah → **Pass** → Save | Step 20 becomes the next action |
| 9 | Repeat through step 60 | Unit **Complete**; Production Orders shows 1 completed, 7 remaining |
| 10 | Refresh the browser / Reload from database | Everything is still there |
| 11 | PO2-203-002: step 10 → **Fail** with no defect | "A failed inspection needs at least one defect code." |
| 12 | Tick D-02 → Save | Unit **On hold – rework required**; no further step can start |

## 5. Business rules (enforced in `03_functions.sql`)

| Control | Rules | Database operation |
|---|---|---|
| Release | Order exists, status Planned, quantity > 0, no units yet, release date given | INSERT `production_item` ×QuantityPlanned (ID `PO2-203-001`, barcode `BC-PO2-203-001`); UPDATE `production_order` → Released, ReleaseDate. One transaction. |
| Start | Operator role; step on the order's locked routing; previous step completed and passed inspection if required; no duplicate; one step at a time; unit not on hold | INSERT `operation_activity` (AttemptNo 1, StartTime now, In Progress). First start → order In Progress |
| Complete | Activity must be In Progress | UPDATE `operation_activity` EndTime, Completed. Last unit done → order Completed |
| Inspect | Step requires inspection; operation completed; one per activity; Inspector role; Pass/Fail; Fail needs ≥ 1 valid defect code | INSERT `inspection` (+ `inspection_defect`) |

**Derived fields:** item status (Not started / In progress / Awaiting inspection / On hold – rework required / Complete), Unit n of N, units released / completed / remaining. See `_item_status()` in `03_functions.sql`.

## 6. "Do you understand your application?" cheat sheet

| Question | Answer |
|---|---|
| Where do the orders come from? | `rpc('list_production_orders')` → PRODUCTION_ORDER joined to ROUTING, ITEM, PRODUCTION_ALLOCATION, SALES_ORDER_LINE, SALES_ORDER |
| What does Release do? | `rpc('release_production_order')` locks the order row, checks the rules, inserts one PRODUCTION_ITEM per planned unit and sets OrderStatus = Released |
| How does lookup find a barcode? | `lookup_production_item` matches `production_item_id` **or** `barcode` (trimmed, upper-cased) |
| How does the app know which step is next? | `_start_block_reason()` runs for every step; the first one with no reason is the next step |
| Which table does Start insert into? | OPERATION_ACTIVITY (ProductionItemID, RoutingStepID, EmployeeID, AttemptNo = 1, StartTime, ActivityStatus = 'In Progress') |
| Why can't step 20 start before step 10 is inspected? | `_start_block_reason()` checks the previous step's activity is Completed and, if RequiresInspection, that its INSPECTION.Result = 'Pass' |
| How is the routing revision locked? | It's read from PRODUCTION_ORDER.RoutingID, never from the "current" routing |
| How do you prove it was saved? | Confirmations appear only after the database call succeeds; the screen re-reads from the database; refresh still shows it; you can also open the tables in Supabase |

## 7. Code map

```
src/api.js                         every database call (one function per RPC)
src/App.jsx                        tabs, messages, loading the unit
src/components/OrdersScreen.jsx    S1 Production Orders (search, filter, units list)
src/components/ReleasePanel.jsx    S2 Release Order
src/components/ItemLookup.jsx      S3 Item Lookup
src/components/ItemDetails.jsx     S4 header
src/components/CurrentStep.jsx     S4 Start / Complete / Record inspection
src/components/RoutingTable.jsx    S4 history table
supabase/03_functions.sql          all business rules
```

**Not in the MVP:** rework authorization after a Fail, corrections, material shortage / inventory, work assignment.
