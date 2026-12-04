import { useEffect, useState } from 'react'
import { completeOperation, recordInspection, startOperation } from '../api'
import { fmtTime } from '../format'

// S4 — Item Tracking: the one action that applies to this unit right now
//   Start (operator) → Complete → Record inspection (if required) → next step …
export default function CurrentStep({ item, employees, defectCodes, onSaved, onError }) {
  const operators = employees.filter((e) => e.role === 'Operator')
  const inspectors = employees.filter((e) => e.role === 'Inspector')

  const inProgress = item.steps.find((s) => s.activity?.activity_status === 'In Progress')
  const toInspect = item.steps.find((s) =>
    s.requires_inspection && s.activity?.activity_status === 'Completed' && !s.inspection)
  const toStart = item.steps.find((s) => s.can_start)
  const step = inProgress ?? toInspect ?? toStart
  const mode = inProgress ? 'complete' : toInspect ? 'inspect' : toStart ? 'start' : null

  const [operatorId, setOperatorId] = useState('')
  const [inspectorId, setInspectorId] = useState('')
  const [result, setResult] = useState('')
  const [defects, setDefects] = useState([])
  const [saving, setSaving] = useState(false)

  // Clear the inspection form whenever the unit reloads
  useEffect(() => { setResult(''); setDefects([]) }, [item])

  async function run(fn, message) {
    setSaving(true)
    try {
      await fn()
      await onSaved(message) // confirmation shown only after the database write succeeded
    } catch (err) {
      onError(err.message)
    } finally {
      setSaving(false)
    }
  }

  function start(e) {
    e.preventDefault()
    if (!operatorId) return onError('Choose an operator before starting.')
    const op = operators.find((o) => o.employee_id === operatorId)
    run(() => startOperation(item.production_item_id, step.routing_step_id, operatorId),
      `Started step ${step.sequence_no} (${step.operation_name}) on ${item.production_item_id} — operator ${op.employee_name}.`)
  }

  function complete() {
    run(() => completeOperation(step.activity.activity_id),
      `Step ${step.sequence_no} (${step.operation_name}) completed` +
      (step.requires_inspection ? ' — an inspection is now required.' : '.'))
  }

  function inspect(e) {
    e.preventDefault()
    if (!inspectorId) return onError('Choose an inspector.')
    if (!result) return onError('Choose Pass or Fail.')
    if (result === 'Fail' && defects.length === 0) return onError('A failed inspection needs at least one defect code.')
    run(() => recordInspection(step.activity.activity_id, inspectorId, result, result === 'Fail' ? defects : []),
      `Inspection recorded for step ${step.sequence_no} (${step.operation_name}): ${result}.`)
  }

  const toggleDefect = (code) =>
    setDefects((d) => (d.includes(code) ? d.filter((x) => x !== code) : [...d, code]))

  if (!mode) {
    const done = item.item_status === 'Complete'
    return (
      <section className={`card next ${done ? 'done' : 'hold'}`} aria-labelledby="next-h">
        <h2 id="next-h">Next action</h2>
        <p>
          {done
            ? `All routing steps are complete for ${item.production_item_id}. This unit is ready for final quality.`
            : item.item_status === 'On hold – rework required'
              ? 'This unit failed an inspection and is on hold. A supervisor must authorize rework (not part of this MVP).'
              : 'No operation can start right now.'}
        </p>
      </section>
    )
  }

  return (
    <section className="card next" aria-labelledby="next-h">
      <h2 id="next-h">
        Next action — step {step.sequence_no}: {step.operation_id} {step.operation_name}
        {step.requires_inspection && <span className="badge warn">Inspection required</span>}
      </h2>

      {mode === 'start' && (
        <form onSubmit={start} className="row">
          <div className="field grow">
            <label htmlFor="operator">Operator</label>
            <select id="operator" value={operatorId} onChange={(e) => setOperatorId(e.target.value)}>
              <option value="">Select operator…</option>
              {operators.map((o) => (
                <option key={o.employee_id} value={o.employee_id}>{o.employee_id} · {o.employee_name}</option>
              ))}
            </select>
          </div>
          <button type="submit" disabled={saving}>{saving ? 'Saving…' : 'Start operation'}</button>
        </form>
      )}

      {mode === 'complete' && (
        <div className="row">
          <p className="grow">
            In progress — started by <strong>{step.activity.employee_name}</strong> at {fmtTime(step.activity.start_time)}.
          </p>
          <button onClick={complete} disabled={saving}>{saving ? 'Saving…' : 'Complete operation'}</button>
        </div>
      )}

      {mode === 'inspect' && (
        <form onSubmit={inspect}>
          <div className="row">
            <div className="field grow">
              <label htmlFor="inspector">Inspector</label>
              <select id="inspector" value={inspectorId} onChange={(e) => setInspectorId(e.target.value)}>
                <option value="">Select inspector…</option>
                {inspectors.map((i) => (
                  <option key={i.employee_id} value={i.employee_id}>{i.employee_id} · {i.employee_name}</option>
                ))}
              </select>
            </div>
            <fieldset className="field">
              <legend>Result</legend>
              <div className="radios">
                {['Pass', 'Fail'].map((r) => (
                  <label key={r} className="radio">
                    <input type="radio" name="result" value={r} checked={result === r} onChange={() => setResult(r)} /> {r}
                  </label>
                ))}
              </div>
            </fieldset>
          </div>
          {result === 'Fail' && (
            <fieldset className="field defects-box">
              <legend>Defect codes (at least one)</legend>
              {defectCodes.map((d) => (
                <label key={d.defect_code} className="radio">
                  <input type="checkbox" checked={defects.includes(d.defect_code)} onChange={() => toggleDefect(d.defect_code)} />
                  {' '}{d.defect_code} — {d.description} ({d.severity})
                </label>
              ))}
            </fieldset>
          )}
          <div className="row">
            <button type="submit" disabled={saving}>{saving ? 'Saving…' : 'Save inspection'}</button>
          </div>
        </form>
      )}
    </section>
  )
}
