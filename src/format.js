export const fmtTime = (iso) =>
  iso
    ? new Date(iso).toLocaleString('en-US', {
        month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit',
      })
    : '—'

export const fmtDate = (d) =>
  d ? new Date(d + 'T00:00:00').toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }) : '—'

// Local date as YYYY-MM-DD (for <input type="date">)
export const todayIso = () => {
  const d = new Date()
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

export const customers = (salesOrders) =>
  salesOrders?.map((s) => `${s.sales_order_id} — ${s.customer_name}`).join('; ') || '—'

// Step status (derived from OPERATION_ACTIVITY + INSPECTION). Shown as text, not colour alone.
export function stepStatus(step) {
  const a = step.activity
  if (!a) return step.can_start ? { label: 'Ready to start', tone: 'ready' } : { label: 'Not started', tone: 'idle' }
  if (a.activity_status === 'In Progress') return { label: 'In progress', tone: 'active' }
  if (step.requires_inspection) {
    if (!step.inspection) return { label: 'Awaiting inspection', tone: 'warn' }
    if (step.inspection.result === 'Fail') return { label: 'Failed inspection', tone: 'bad' }
    return { label: 'Completed · Passed', tone: 'done' }
  }
  return { label: 'Completed', tone: 'done' }
}

const statusTones = {
  Planned: 'idle', Released: 'ready', 'In Progress': 'active', Completed: 'done',
  'Not started': 'idle', 'In progress': 'active', 'Awaiting inspection': 'warn',
  'On hold – rework required': 'bad', Complete: 'done',
}
export const toneFor = (status) => statusTones[status] ?? 'idle'
