-- =====================================================================
-- API functions the React app calls (supabase.rpc(...)).  ISBA 3720 · Group 2
-- MVP: S1 Production Orders · S2 Release Order · S3 Item Lookup · S4 Item Tracking
--
-- Business rules live HERE, in the database, so the browser can't skip them:
--   Release  • only Planned orders • quantity > 0 • never released twice
--            • creates one PRODUCTION_ITEM per planned unit, in one transaction
--   Start    • operator must have Role = 'Operator'
--            • step must be on the order's (locked) routing revision
--            • no duplicate start; one operation in progress per unit
--            • previous step completed, and passed inspection if required
--            • unit not on hold after a failed inspection
--   Complete • only an activity that is In Progress
--   Inspect  • only steps with RequiresInspection • only after Complete
--            • one inspection per activity • Role = 'Inspector'
--            • Result Pass/Fail • Fail needs at least one defect code
--   Order status is kept in step: Planned → Released → In Progress → Completed
--
-- Safe to re-run (create or replace).
-- =====================================================================

-- Old 3-argument version is replaced by one that also takes defect codes
drop function if exists record_inspection(int, text, text);

-- ---------- helper: why can't this step start? (null = OK) ----------
create or replace function _start_block_reason(p_item text, p_step int)
returns text
language plpgsql stable security definer set search_path = public
as $$
declare
  v_item_routing int;
  v_po           text;
  s              record;
  prev           record;
  a              record;
  v_insp         text;
begin
  select po.routing_id, po.production_order_id into v_item_routing, v_po
  from production_item pi join production_order po using (production_order_id)
  where pi.production_item_id = p_item;
  if not found then
    return format('Production item %s does not exist.', p_item);
  end if;

  select rs.*, o.operation_name into s
  from routing_step rs join operation o using (operation_id)
  where rs.routing_step_id = p_step;
  if not found or s.routing_id <> v_item_routing then
    return format('That operation is not on the routing assigned to production order %s.', v_po);
  end if;

  -- unit on hold after a failed inspection
  if exists (select 1 from inspection i join operation_activity oa using (activity_id)
             where oa.production_item_id = p_item and i.result = 'Fail') then
    return 'This unit failed an inspection and is on hold until a supervisor authorizes rework.';
  end if;

  -- duplicate start / already done
  select oa.*, e.employee_name into a
  from operation_activity oa join employee e using (employee_id)
  where oa.production_item_id = p_item and oa.routing_step_id = p_step
  order by oa.attempt_no desc limit 1;
  if found then
    if a.activity_status = 'In Progress' then
      return format('Step %s (%s) is already in progress — started by %s at %s.',
                    s.sequence_no, s.operation_name, a.employee_name,
                    to_char(a.start_time at time zone 'America/Los_Angeles', 'Mon DD HH12:MI AM'));
    end if;
    return format('Step %s (%s) has already been completed for this unit.', s.sequence_no, s.operation_name);
  end if;

  -- one operation at a time per unit
  select rs.sequence_no, o.operation_name into a
  from operation_activity oa
  join routing_step rs using (routing_step_id)
  join operation o using (operation_id)
  where oa.production_item_id = p_item and oa.activity_status = 'In Progress'
  limit 1;
  if found then
    return format('Step %s (%s) is still in progress. Complete it before starting another operation.',
                  a.sequence_no, a.operation_name);
  end if;

  -- previous step must be done (and passed, if inspected)
  select rs.*, o.operation_name into prev
  from routing_step rs join operation o using (operation_id)
  where rs.routing_id = s.routing_id and rs.sequence_no < s.sequence_no
  order by rs.sequence_no desc limit 1;

  if found then
    select oa.* into a
    from operation_activity oa
    where oa.production_item_id = p_item and oa.routing_step_id = prev.routing_step_id
      and oa.activity_status = 'Completed'
    order by oa.attempt_no desc limit 1;
    if not found then
      return format('Out of sequence: step %s (%s) must be completed first.',
                    prev.sequence_no, prev.operation_name);
    end if;

    if prev.requires_inspection then
      select i.result into v_insp
      from inspection i where i.activity_id = a.activity_id
      order by i.inspection_time desc limit 1;
      if v_insp is null then
        return format('Step %s (%s) needs a passed inspection before the next operation can start.',
                      prev.sequence_no, prev.operation_name);
      elsif v_insp <> 'Pass' then
        return format('Step %s (%s) failed inspection. Rework must be authorized by a supervisor.',
                      prev.sequence_no, prev.operation_name);
      end if;
    end if;
  end if;

  return null;
end $$;


-- ---------- helper: derived item status (A2 rule) ----------
create or replace function _item_status(p_item text)
returns text
language plpgsql stable security definer set search_path = public
as $$
declare
  v_routing int;
  last_step record;
  v_act     record;
begin
  select po.routing_id into v_routing
  from production_item pi join production_order po using (production_order_id)
  where pi.production_item_id = p_item;

  if exists (select 1 from inspection i join operation_activity oa using (activity_id)
             where oa.production_item_id = p_item and i.result = 'Fail') then
    return 'On hold – rework required';
  end if;

  if not exists (select 1 from operation_activity where production_item_id = p_item) then
    return 'Not started';
  end if;

  select * into last_step from routing_step
  where routing_id = v_routing order by sequence_no desc limit 1;

  select * into v_act from operation_activity
  where production_item_id = p_item and routing_step_id = last_step.routing_step_id
    and activity_status = 'Completed'
  order by attempt_no desc limit 1;
  if found and (not last_step.requires_inspection or exists (
        select 1 from inspection where activity_id = v_act.activity_id and result = 'Pass')) then
    return 'Complete';
  end if;

  if exists (select 1 from operation_activity oa join routing_step rs using (routing_step_id)
             where oa.production_item_id = p_item and oa.activity_status = 'Completed'
               and rs.requires_inspection
               and not exists (select 1 from inspection i where i.activity_id = oa.activity_id)) then
    return 'Awaiting inspection';
  end if;

  return 'In progress';
end $$;


-- ---------- helper: keep PRODUCTION_ORDER.OrderStatus in step ----------
create or replace function _refresh_order_status(p_po text)
returns void
language plpgsql security definer set search_path = public
as $$
declare v_planned int; v_done int; v_status text;
begin
  select quantity_planned, order_status into v_planned, v_status
  from production_order where production_order_id = p_po;
  if v_status = 'Planned' then return; end if;

  select count(*) into v_done from production_item
  where production_order_id = p_po and _item_status(production_item_id) = 'Complete';

  if v_done >= v_planned then
    update production_order set order_status = 'Completed' where production_order_id = p_po;
  elsif exists (select 1 from operation_activity oa join production_item pi using (production_item_id)
                where pi.production_order_id = p_po) then
    update production_order set order_status = 'In Progress' where production_order_id = p_po;
  end if;
end $$;


-- ---------- helper: one order as JSON (used by S1 and S2) ----------
create or replace function _order_json(p_po text, p_with_steps boolean default false)
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'production_order_id', po.production_order_id,
    'item_code',           i.item_code,
    'item_name',           i.item_name,
    'revision_no',         r.revision_no,
    'quantity_planned',    po.quantity_planned,
    'release_date',        po.release_date,
    'order_status',        po.order_status,
    'units_released',      (select count(*) from production_item pi where pi.production_order_id = po.production_order_id),
    'units_completed',     (select count(*) from production_item pi where pi.production_order_id = po.production_order_id
                              and _item_status(pi.production_item_id) = 'Complete'),
    'sales_orders', coalesce((
        select jsonb_agg(jsonb_build_object('sales_order_id', so.sales_order_id,
                                            'customer_name',  so.customer_name)
                         order by so.sales_order_id)
        from production_allocation pa
        join sales_order_line sol using (sales_order_line_id)
        join sales_order so using (sales_order_id)
        where pa.production_order_id = po.production_order_id), '[]'::jsonb),
    'steps', case when p_with_steps then (
        select jsonb_agg(jsonb_build_object('sequence_no', rs.sequence_no,
                                            'operation_id', rs.operation_id,
                                            'operation_name', o.operation_name,
                                            'requires_inspection', rs.requires_inspection)
                         order by rs.sequence_no)
        from routing_step rs join operation o using (operation_id)
        where rs.routing_id = r.routing_id) end
  )
  from production_order po
  join routing r on r.routing_id = po.routing_id
  join item i    on i.item_id = r.item_id
  where po.production_order_id = p_po;
$$;


-- ---------- S1: Production Orders ----------
create or replace function list_production_orders()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce(jsonb_agg(_order_json(production_order_id) order by production_order_id), '[]'::jsonb)
  from production_order;
$$;

create or replace function list_order_items(p_production_order_id text)
returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'production_item_id', production_item_id,
           'barcode',            barcode,
           'item_status',        _item_status(production_item_id))
         order by production_item_id), '[]'::jsonb)
  from production_item where production_order_id = p_production_order_id;
$$;


-- ---------- S2: Release Production Order ----------
create or replace function get_production_order(p_production_order_id text)
returns jsonb
language sql stable security definer set search_path = public
as $$ select _order_json(upper(trim(p_production_order_id)), true) $$;

create or replace function release_production_order(
  p_production_order_id text, p_release_date date)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_po record;
begin
  -- lock the order so a double click can't release it twice
  select * into v_po from production_order
  where production_order_id = p_production_order_id for update;
  if not found then
    raise exception 'Production order % does not exist.', coalesce(p_production_order_id, '(none)');
  end if;
  if v_po.order_status <> 'Planned' then
    raise exception 'Production order % is already %. Only Planned orders can be released.',
      v_po.production_order_id, v_po.order_status;
  end if;
  if exists (select 1 from production_item where production_order_id = v_po.production_order_id) then
    raise exception 'Production order % already has units. It cannot be released twice.', v_po.production_order_id;
  end if;
  if v_po.quantity_planned is null or v_po.quantity_planned <= 0 then
    raise exception 'Production order % has no quantity to build.', v_po.production_order_id;
  end if;
  if p_release_date is null then
    raise exception 'Enter a release date.';
  end if;

  insert into production_item (production_item_id, production_order_id, barcode)
  select v_po.production_order_id || '-' || lpad(n::text, 3, '0'),
         v_po.production_order_id,
         'BC-' || v_po.production_order_id || '-' || lpad(n::text, 3, '0')
  from generate_series(1, v_po.quantity_planned) n;

  update production_order
     set order_status = 'Released', release_date = p_release_date
   where production_order_id = v_po.production_order_id;

  return jsonb_build_object('production_order_id', v_po.production_order_id,
                            'units_created', v_po.quantity_planned,
                            'first_item', v_po.production_order_id || '-001',
                            'last_item',  v_po.production_order_id || '-' || lpad(v_po.quantity_planned::text, 3, '0'));
end $$;


-- ---------- S3 + S4: Item Lookup / Item Tracking (by ID or barcode) ----------
drop function if exists lookup_production_item(text);
create or replace function lookup_production_item(p_production_item_id text)
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'production_item_id', pi.production_item_id,
    'barcode',            pi.barcode,
    'item_status',        _item_status(pi.production_item_id),
    'unit_no',            (select count(*) from production_item x
                           where x.production_order_id = pi.production_order_id
                             and x.production_item_id <= pi.production_item_id),
    'production_order', jsonb_build_object(
        'production_order_id', po.production_order_id,
        'quantity_planned',    po.quantity_planned,
        'release_date',        po.release_date,
        'order_status',        po.order_status),
    'item', jsonb_build_object('item_code', i.item_code, 'item_name', i.item_name),
    'routing', jsonb_build_object('revision_no', r.revision_no, 'routing_status', r.routing_status),
    'sales_orders', coalesce((
        select jsonb_agg(jsonb_build_object('sales_order_id', so.sales_order_id,
                                            'customer_name',  so.customer_name)
                         order by so.sales_order_id)
        from production_allocation pa
        join sales_order_line sol using (sales_order_line_id)
        join sales_order so using (sales_order_id)
        where pa.production_order_id = po.production_order_id), '[]'::jsonb),
    'steps', (
        select jsonb_agg(jsonb_build_object(
                 'routing_step_id',     rs.routing_step_id,
                 'sequence_no',         rs.sequence_no,
                 'operation_id',        rs.operation_id,
                 'operation_name',      o.operation_name,
                 'requires_inspection', rs.requires_inspection,
                 'activity',            act.activity,
                 'inspection',          insp.inspection,
                 'can_start',           _start_block_reason(pi.production_item_id, rs.routing_step_id) is null)
               order by rs.sequence_no)
        from routing_step rs
        join operation o using (operation_id)
        left join lateral (
          select oa.activity_id, jsonb_build_object(
                   'activity_id',     oa.activity_id,
                   'attempt_no',      oa.attempt_no,
                   'employee_id',     e.employee_id,
                   'employee_name',   e.employee_name,
                   'start_time',      oa.start_time,
                   'end_time',        oa.end_time,
                   'activity_status', oa.activity_status) as activity
          from operation_activity oa join employee e using (employee_id)
          where oa.production_item_id = pi.production_item_id
            and oa.routing_step_id = rs.routing_step_id
          order by oa.attempt_no desc limit 1) act on true
        left join lateral (
          select jsonb_build_object(
                   'inspection_id',   ins.inspection_id,
                   'result',          ins.result,
                   'inspector_name',  e.employee_name,
                   'inspection_time', ins.inspection_time,
                   'defects', coalesce((
                      select jsonb_agg(jsonb_build_object('defect_code', d.defect_code,
                                                          'description', d.description)
                                       order by d.defect_code)
                      from inspection_defect idf join defect_code d using (defect_code)
                      where idf.inspection_id = ins.inspection_id), '[]'::jsonb)) as inspection
          from inspection ins join employee e on e.employee_id = ins.inspector_id
          where ins.activity_id = act.activity_id
          order by ins.inspection_time desc limit 1) insp on true
        where rs.routing_id = r.routing_id)
  )
  from production_item pi
  join production_order po using (production_order_id)
  join routing r  on r.routing_id = po.routing_id
  join item i     on i.item_id = r.item_id
  where pi.production_item_id = upper(trim(p_production_item_id))
     or pi.barcode            = upper(trim(p_production_item_id))
  limit 1;
$$;


-- ---------- reference lists for the pickers ----------
create or replace function list_employees()
returns table (employee_id text, employee_name text, role text)
language sql stable security definer set search_path = public
as $$ select employee_id, employee_name, role from employee order by employee_id $$;

create or replace function list_defect_codes()
returns table (defect_code text, description text, category text, severity text)
language sql stable security definer set search_path = public
as $$ select defect_code, description, category, severity from defect_code order by defect_code $$;


-- ---------- S4: Start ----------
create or replace function start_operation(
  p_production_item_id text, p_routing_step_id int, p_employee_id text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_reason text;
  v_row    operation_activity;
  v_po     text;
begin
  if p_employee_id is null or p_employee_id = '' then
    raise exception 'Choose an operator before starting.';
  end if;
  if not exists (select 1 from employee where employee_id = p_employee_id and role = 'Operator') then
    raise exception 'Only an employee with the Operator role can start an operation.';
  end if;

  -- lock the unit so two clicks/tabs can't both start the same step
  select production_order_id into v_po from production_item
  where production_item_id = p_production_item_id for update;

  v_reason := _start_block_reason(p_production_item_id, p_routing_step_id);
  if v_reason is not null then
    raise exception '%', v_reason;
  end if;

  insert into operation_activity
    (production_item_id, routing_step_id, employee_id, attempt_no, start_time, activity_status)
  values
    (p_production_item_id, p_routing_step_id, p_employee_id, 1, now(), 'In Progress')
  returning * into v_row;

  perform _refresh_order_status(v_po);
  return to_jsonb(v_row);
end $$;


-- ---------- S4: Complete ----------
create or replace function complete_operation(p_activity_id int)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare v_row operation_activity; v_po text;
begin
  update operation_activity
     set end_time = now(), activity_status = 'Completed'
   where activity_id = p_activity_id and activity_status = 'In Progress'
  returning * into v_row;
  if not found then
    raise exception 'This operation is not in progress, so it cannot be completed.';
  end if;

  select production_order_id into v_po from production_item
  where production_item_id = v_row.production_item_id;
  perform _refresh_order_status(v_po);
  return to_jsonb(v_row);
end $$;


-- ---------- S4: Record inspection ----------
create or replace function record_inspection(
  p_activity_id int, p_inspector_id text, p_result text, p_defect_codes text[] default '{}')
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_needs  boolean;
  v_status text;
  v_item   text;
  v_po     text;
  v_row    inspection;
  v_code   text;
begin
  select rs.requires_inspection, oa.activity_status, oa.production_item_id
    into v_needs, v_status, v_item
  from operation_activity oa join routing_step rs using (routing_step_id)
  where oa.activity_id = p_activity_id;

  if not found then raise exception 'That operation record does not exist.'; end if;
  if not v_needs then raise exception 'This step does not require an inspection.'; end if;
  if v_status <> 'Completed' then raise exception 'Complete the operation before inspecting it.'; end if;
  if exists (select 1 from inspection where activity_id = p_activity_id) then
    raise exception 'An inspection has already been recorded for this operation.';
  end if;
  if p_inspector_id is null or p_inspector_id = '' then
    raise exception 'Choose an inspector.';
  end if;
  if not exists (select 1 from employee where employee_id = p_inspector_id and role = 'Inspector') then
    raise exception 'Only an employee with the Inspector role can record an inspection.';
  end if;
  if p_result is null or p_result not in ('Pass','Fail') then
    raise exception 'Choose Pass or Fail.';
  end if;
  if p_result = 'Fail' and coalesce(cardinality(p_defect_codes), 0) = 0 then
    raise exception 'A failed inspection needs at least one defect code.';
  end if;
  if p_result = 'Pass' and coalesce(cardinality(p_defect_codes), 0) > 0 then
    raise exception 'Defect codes are only recorded on a failed inspection.';
  end if;

  insert into inspection (activity_id, inspector_id, inspection_time, result)
  values (p_activity_id, p_inspector_id, now(), p_result)
  returning * into v_row;

  foreach v_code in array coalesce(p_defect_codes, '{}') loop
    if not exists (select 1 from defect_code where defect_code = v_code) then
      raise exception 'Unknown defect code %.', v_code;   -- rolls back the whole inspection
    end if;
    insert into inspection_defect (inspection_id, defect_code)
    values (v_row.inspection_id, v_code)
    on conflict (inspection_id, defect_code) do nothing;
  end loop;

  select production_order_id into v_po from production_item where production_item_id = v_item;
  perform _refresh_order_status(v_po);
  return to_jsonb(v_row);
end $$;


-- ---------- Permissions: the browser (anon key) may only call these ----------
revoke all on function _start_block_reason(text,int)  from public;
revoke all on function _item_status(text)             from public;
revoke all on function _refresh_order_status(text)    from public;
revoke all on function _order_json(text,boolean)      from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function _start_block_reason(text,int) from anon, authenticated;
    revoke all on function _item_status(text)             from anon, authenticated;
    revoke all on function _refresh_order_status(text)    from anon, authenticated;
    revoke all on function _order_json(text,boolean)      from anon, authenticated;
    grant execute on function list_production_orders()                      to anon, authenticated;
    grant execute on function list_order_items(text)                        to anon, authenticated;
    grant execute on function get_production_order(text)                    to anon, authenticated;
    grant execute on function release_production_order(text,date)          to anon, authenticated;
    grant execute on function lookup_production_item(text)                  to anon, authenticated;
    grant execute on function list_employees()                              to anon, authenticated;
    grant execute on function list_defect_codes()                           to anon, authenticated;
    grant execute on function start_operation(text,int,text)                to anon, authenticated;
    grant execute on function complete_operation(int)                       to anon, authenticated;
    grant execute on function record_inspection(int,text,text,text[])       to anon, authenticated;
  end if;
end $$;
