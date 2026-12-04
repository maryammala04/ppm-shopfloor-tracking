// Every call to the database goes through this file.
// Each function maps to one Postgres function in supabase/03_functions.sql,
// where the business rules and validation live.
import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY

export const isConfigured = Boolean(url && anonKey)
const supabase = isConfigured ? createClient(url, anonKey) : null

async function call(fn, args) {
  if (!supabase) throw new Error('Supabase is not configured. Add your keys to .env.local.')
  const { data, error } = await supabase.rpc(fn, args)
  if (error) throw new Error(error.message)
  return data
}

// ---------- S1 Production Orders ----------
export const listProductionOrders = () => call('list_production_orders')
export const listOrderItems = (poId) => call('list_order_items', { p_production_order_id: poId })

// ---------- S2 Release Production Order ----------
export const getProductionOrder = (poId) => call('get_production_order', { p_production_order_id: poId })
// Creates one PRODUCTION_ITEM per planned unit and sets OrderStatus = 'Released'
export const releaseProductionOrder = (poId, releaseDate) =>
  call('release_production_order', { p_production_order_id: poId, p_release_date: releaseDate })

// ---------- S3 Item Lookup (Production Item ID or barcode) ----------
// Returns null when nothing matches.
export const lookupProductionItem = (idOrBarcode) =>
  call('lookup_production_item', { p_production_item_id: idOrBarcode })

// ---------- S4 Item Tracking ----------
export const listEmployees = () => call('list_employees')
export const listDefectCodes = () => call('list_defect_codes')

// INSERT into OPERATION_ACTIVITY (operator, step, start time)
export const startOperation = (productionItemId, routingStepId, employeeId) =>
  call('start_operation', {
    p_production_item_id: productionItemId,
    p_routing_step_id: routingStepId,
    p_employee_id: employeeId,
  })

// UPDATE OPERATION_ACTIVITY (end time, status = Completed)
export const completeOperation = (activityId) =>
  call('complete_operation', { p_activity_id: activityId })

// INSERT into INSPECTION (+ INSPECTION_DEFECT rows on a Fail)
export const recordInspection = (activityId, inspectorId, result, defectCodes = []) =>
  call('record_inspection', {
    p_activity_id: activityId,
    p_inspector_id: inspectorId,
    p_result: result,
    p_defect_codes: defectCodes,
  })
