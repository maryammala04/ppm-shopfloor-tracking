-- =====================================================================
-- PPM Traceability — schema from the Consensus ERD (ISBA 3720, Group 2)
-- Run in Supabase: SQL Editor → paste → Run.  (Order: 01, 02, 03, 04)
-- If your group's Supabase tables already exist with these names, skip
-- this file and only run 03_functions.sql (adjust names if they differ).
-- =====================================================================

-- ---------- Master data ----------
create table item_type (
  item_type_id  serial primary key,
  type_code     text not null unique,          -- FG / SA / RM
  type_name     text not null
);

create table item (
  item_id               serial primary key,
  item_type_id          int  not null references item_type,
  item_code             text not null unique,  -- e.g. FG2-100
  item_name             text not null,
  description           text,
  base_unit_of_measure  text not null default 'EA'
);

create table bom_component (
  bom_component_id   serial primary key,
  parent_item_id     int not null references item(item_id),
  component_item_id  int not null references item(item_id),
  quantity_per       numeric not null check (quantity_per > 0),
  check (parent_item_id <> component_item_id),
  unique (parent_item_id, component_item_id)
);

create table operation (
  operation_id    text primary key,            -- e.g. OP-10
  operation_name  text not null,
  description     text
);

create table routing (
  routing_id      serial primary key,
  item_id         int  not null references item,
  revision_no     text not null,               -- A / B
  effective_date  date not null,
  obsolete_date   date,
  routing_status  text not null default 'Released',
  unique (item_id, revision_no)
);

create table routing_step (
  routing_step_id     serial primary key,
  routing_id          int  not null references routing,
  operation_id        text not null references operation,
  sequence_no         int  not null check (sequence_no > 0),
  requires_inspection boolean not null default false,
  unique (routing_id, sequence_no)
);

create table employee (
  employee_id    text primary key,             -- e.g. E-201
  employee_name  text not null,
  role           text not null                 -- Operator / Inspector / Supervisor
);

-- ---------- Demand & production ----------
create table sales_order (
  sales_order_id  text primary key,            -- e.g. SO2-101
  customer_name   text not null,
  order_date      date not null,
  order_status    text not null default 'Open'
);

create table sales_order_line (
  sales_order_line_id  serial primary key,
  sales_order_id       text not null references sales_order,
  item_id              int  not null references item,
  quantity_ordered     int  not null check (quantity_ordered > 0)
);

create table production_order (
  production_order_id  text primary key,       -- e.g. PO2-201
  routing_id           int  not null references routing,
  quantity_planned     int  not null check (quantity_planned > 0),
  release_date         date,
  order_status         text not null default 'Planned'
);

create table production_allocation (
  production_allocation_id  serial primary key,
  sales_order_line_id       int  not null references sales_order_line,
  production_order_id       text not null references production_order,
  allocated_quantity        int  not null check (allocated_quantity > 0),
  unique (sales_order_line_id, production_order_id)
);

create table production_item (
  production_item_id   text primary key,       -- the "Production Item ID" typed in the app
  production_order_id  text not null references production_order,
  barcode              text not null unique
);

-- ---------- Shop-floor tracking ----------
create table defect_code (
  defect_code  text primary key,
  description  text not null,
  category     text,
  severity     text
);

create table operation_activity (
  activity_id                serial primary key,
  production_item_id         text not null references production_item,
  routing_step_id            int  not null references routing_step,
  employee_id                text not null references employee,
  rework_authorization_id    int,              -- FK added below (circular)
  attempt_no                 int  not null default 1 check (attempt_no > 0),
  start_time                 timestamptz not null default now(),
  end_time                   timestamptz,
  activity_status            text not null default 'In Progress'
                             check (activity_status in ('In Progress','Completed')),
  unique (production_item_id, routing_step_id, attempt_no),
  check (attempt_no = 1 or rework_authorization_id is not null)
);

create table inspection (
  inspection_id    serial primary key,
  activity_id      int  not null references operation_activity,
  inspector_id     text not null references employee(employee_id),
  inspection_time  timestamptz not null default now(),
  result           text not null check (result in ('Pass','Fail'))
);

create table inspection_defect (
  inspection_defect_id  serial primary key,
  inspection_id         int  not null references inspection,
  defect_code           text not null references defect_code,
  unique (inspection_id, defect_code)
);

create table rework_authorization (
  rework_authorization_id     serial primary key,
  inspection_id               int  not null unique references inspection,
  supervisor_id               text not null references employee(employee_id),
  return_to_routing_step_id   int  not null references routing_step,
  authorized_time             timestamptz not null default now(),
  instructions                text
);

alter table operation_activity
  add constraint operation_activity_rework_fk
  foreign key (rework_authorization_id) references rework_authorization;

create table correction (
  correction_id               serial primary key,
  activity_id                 int references operation_activity,
  inspection_id               int references inspection,
  corrected_by_employee_id    text not null references employee(employee_id),
  correction_time             timestamptz not null default now(),
  correction_type             text not null,
  field_name                  text,
  old_value                   text,
  new_value                   text,
  reason                      text not null,
  reverses_correction_id      int references correction,
  check ((activity_id is null) <> (inspection_id is null))   -- exactly one
);

-- ---------- Security: no direct table access from the browser ----------
-- The React app only calls the functions in 03_functions.sql.
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;
