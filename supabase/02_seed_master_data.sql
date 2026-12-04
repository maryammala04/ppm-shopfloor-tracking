-- =====================================================================
-- Group 2 master data, routings, sales orders, production orders
-- Source: Group2_TraceabilityData.docx
-- =====================================================================

insert into item_type (type_code, type_name) values
  ('FG','Finished Good'), ('SA','Subassembly'), ('RM','Raw Material');

insert into item (item_type_id, item_code, item_name)
select t.item_type_id, v.code, v.name
from (values
  ('FG2-100','Motor Mount Assembly','FG'),
  ('FG2-110','Heavy Motor Mount','FG'),
  ('SA2-100','Base Support Subassembly','SA'),
  ('RM2-100','Steel Base Plate Large','RM'),
  ('RM2-110','Upright Bracket','RM'),
  ('RM2-120','Rubber Pad','RM'),
  ('RM2-130','M8 Bolt','RM'),
  ('RM2-140','M8 Nut','RM'),
  ('RM2-150','Washer','RM')
) v(code, name, type) join item_type t on t.type_code = v.type;

-- Bill of materials
insert into bom_component (parent_item_id, component_item_id, quantity_per)
select p.item_id, c.item_id, v.qty
from (values
  ('SA2-100','RM2-100',1), ('SA2-100','RM2-110',1), ('SA2-100','RM2-130',4), ('SA2-100','RM2-140',4),
  ('FG2-100','SA2-100',1), ('FG2-100','RM2-120',4), ('FG2-100','RM2-150',4),
  ('FG2-110','SA2-100',2), ('FG2-110','RM2-120',8), ('FG2-110','RM2-150',8)
) v(parent, comp, qty)
join item p on p.item_code = v.parent
join item c on c.item_code = v.comp;

insert into operation (operation_id, operation_name) values
  ('OP-10','Material preparation and cutting'),
  ('OP-20','Drilling and hole preparation'),
  ('OP-30','Mechanical assembly'),
  ('OP-40','Bolt and nut fastening'),
  ('OP-50','Base support installation'),
  ('OP-60','Rubber pad installation'),
  ('OP-70','Final alignment and adjustment'),
  ('OP-80','Load and stability testing'),
  ('OP-90','Quality inspection'),
  ('OP-100','Packaging and labeling');

-- Routings (headers)
insert into routing (item_id, revision_no, effective_date)
select i.item_id, v.rev, date '2026-11-01'
from (values ('SA2-100','A'), ('FG2-100','A'), ('FG2-100','B'), ('FG2-110','A')) v(code, rev)
join item i on i.item_code = v.code;

-- Routing steps: (item, revision, sequence, operation, inspection?)
insert into routing_step (routing_id, operation_id, sequence_no, requires_inspection)
select r.routing_id, v.op, v.seq, v.insp
from (values
  ('SA2-100','A',10,'OP-10',false), ('SA2-100','A',20,'OP-20',true),
  ('SA2-100','A',30,'OP-30',false), ('SA2-100','A',40,'OP-40',true),

  ('FG2-100','A',10,'OP-50',false), ('FG2-100','A',20,'OP-60',false),
  ('FG2-100','A',30,'OP-40',false), ('FG2-100','A',40,'OP-70',true),
  ('FG2-100','A',50,'OP-80',true),  ('FG2-100','A',60,'OP-100',false),

  ('FG2-100','B',10,'OP-50',true),  ('FG2-100','B',20,'OP-40',true),
  ('FG2-100','B',30,'OP-60',true),  ('FG2-100','B',40,'OP-70',true),
  ('FG2-100','B',50,'OP-80',true),  ('FG2-100','B',60,'OP-100',false),

  ('FG2-110','A',10,'OP-50',true),  ('FG2-110','A',20,'OP-30',false),
  ('FG2-110','A',30,'OP-40',true),  ('FG2-110','A',40,'OP-60',false),
  ('FG2-110','A',50,'OP-70',true),  ('FG2-110','A',60,'OP-80',true),
  ('FG2-110','A',70,'OP-100',false)
) v(code, rev, seq, op, insp)
join item i on i.item_code = v.code
join routing r on r.item_id = i.item_id and r.revision_no = v.rev;

-- Sales orders
insert into sales_order (sales_order_id, customer_name, order_date) values
  ('SO2-101','Coastal Drive Systems',          '2026-11-02'),
  ('SO2-102','Pacific Machinery Solutions',    '2026-11-03'),
  ('SO2-103','Western Industrial Maintenance', '2026-11-04');

insert into sales_order_line (sales_order_id, item_id, quantity_ordered)
select v.so, i.item_id, v.qty
from (values ('SO2-101','FG2-100',10), ('SO2-101','FG2-110',5),
             ('SO2-102','FG2-100',8),  ('SO2-102','FG2-110',6),
             ('SO2-103','FG2-100',7)) v(so, code, qty)
join item i on i.item_code = v.code;

-- Production orders = ordered − stock already allocated
--   PO2-201: 10−4=6   PO2-202: 5−1=4   PO2-203: 8−0=8   PO2-204: 6−2=4   PO2-205: 7−3=4
insert into production_order (production_order_id, routing_id, quantity_planned, release_date)
select v.po, r.routing_id, v.qty, date '2026-11-06'
from (values ('PO2-201','FG2-100','A',6), ('PO2-202','FG2-110','A',4),
             ('PO2-203','FG2-100','B',8), ('PO2-204','FG2-110','A',4),
             ('PO2-205','FG2-100','A',4)) v(po, code, rev, qty)
join item i on i.item_code = v.code
join routing r on r.item_id = i.item_id and r.revision_no = v.rev;

insert into production_allocation (sales_order_line_id, production_order_id, allocated_quantity)
select sol.sales_order_line_id, v.po, v.qty
from (values ('PO2-201','SO2-101','FG2-100',6), ('PO2-202','SO2-101','FG2-110',4),
             ('PO2-203','SO2-102','FG2-100',8), ('PO2-204','SO2-102','FG2-110',4),
             ('PO2-205','SO2-103','FG2-100',4)) v(po, so, code, qty)
join item i on i.item_code = v.code
join sales_order_line sol on sol.sales_order_id = v.so and sol.item_id = i.item_id;
