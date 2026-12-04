-- =====================================================================
-- Reference data the app needs that is NOT in the Traceability Data doc:
-- employees (operators / inspector / supervisor) and defect codes.
-- Production items are NOT created here: the app creates them when an
-- order is released (S2). Safe to re-run.
-- =====================================================================

insert into employee (employee_id, employee_name, role) values
  ('E-201','Ana Lopez','Operator'),
  ('E-202','Ben Carter','Operator'),
  ('E-203','Priya Shah','Inspector'),
  ('E-204','Marcus Lee','Supervisor')
on conflict (employee_id) do nothing;

insert into defect_code (defect_code, description, category, severity) values
  ('D-01','Misaligned bracket','Assembly','Major'),
  ('D-02','Loose fastener','Fastening','Major'),
  ('D-03','Surface scratch','Cosmetic','Minor')
on conflict (defect_code) do nothing;
