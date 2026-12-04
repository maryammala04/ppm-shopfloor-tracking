-- =====================================================================
-- ONE-TIME RESET before the MVP demo.
-- Removes the demo units the old 04 script created, plus any test
-- activity/inspection rows, and puts all five production orders back to
-- Planned so they can be released from the app (S2).
-- Master data, sales orders, production orders, employees and defect
-- codes are NOT touched.
-- =====================================================================

begin;
delete from correction;
delete from inspection_defect;
update operation_activity set rework_authorization_id = null;
delete from rework_authorization;
delete from inspection;
delete from operation_activity;
delete from production_item;
update production_order set order_status = 'Planned', release_date = date '2026-11-06';
commit;
