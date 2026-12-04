import { useEffect, useRef, useState } from 'react'
import { getProductionOrder, releaseProductionOrder } from '../api'
import { customers, todayIso } from '../format'

// S2 — Release Production Order
export default function ReleasePanel({ poId, onDone, onCancel, onError }) {
  const [po, setPo] = useState(null)
  const [releaseDate, setReleaseDate] = useState(todayIso())
  const [saving, setSaving] = useState(false)
  const headingRef = useRef(null)

  // Accessibility: move keyboard/screen-reader focus to the panel when it opens (WCAG 2.4.3)
  useEffect(() => { headingRef.current?.focus() }, [poId])

  useEffect(() => {
    getProductionOrder(poId).then(setPo).catch((e) => onError(e.message))
  }, [poId]) // eslint-disable-line react-hooks/exhaustive-deps

  async function confirm(e) {
    e.preventDefault()
    if (!releaseDate) { onError('Enter a release date.'); return }
    setSaving(true)
    try {
      // The database re-checks every rule and creates the units in one transaction.
      onDone(await releaseProductionOrder(poId, releaseDate))
    } catch (err) {
      onError(`Could not release ${poId}: ${err.message}`)
    } finally {
      setSaving(false)
    }
  }

  return (
    <section className="card release" aria-labelledby="release-h">
      <h2 id="release-h" ref={headingRef} tabIndex={-1}>Release Production Order {poId}</h2>
      {!po ? <p className="hint">Loading…</p> : (
        <form onSubmit={confirm}>
          <dl className="grid">
            <div><dt>Product</dt><dd>{po.item_code} — {po.item_name}</dd></div>
            <div><dt>Quantity to build</dt><dd>{po.quantity_planned} units</dd></div>
            <div><dt>Customer demand</dt><dd>{customers(po.sales_orders)}</dd></div>
            <div><dt>Authorized routing</dt><dd>Rev {po.revision_no} (locked to this order)</dd></div>
          </dl>

          <div className="table-wrap">
            <table className="compact">
              <caption>Routing Rev {po.revision_no} — the units will follow these steps</caption>
              <thead><tr><th scope="col">Seq</th><th scope="col">Operation</th><th scope="col">Inspection</th></tr></thead>
              <tbody>
                {po.steps.map((s) => (
                  <tr key={s.sequence_no}>
                    <td>{s.sequence_no}</td>
                    <td>{s.operation_id} {s.operation_name}</td>
                    <td>{s.requires_inspection ? 'Required' : '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <div className="row">
            <div className="field">
              <label htmlFor="release-date">Release date</label>
              <input id="release-date" type="date" value={releaseDate} required
                onChange={(e) => setReleaseDate(e.target.value)} />
            </div>
            <p className="hint grow">
              Creates {po.quantity_planned} production items ({poId}-001 to {poId}-{String(po.quantity_planned).padStart(3, '0')})
              with barcodes, and sets the order to Released.
            </p>
          </div>
          <div className="row">
            <button type="submit" disabled={saving}>{saving ? 'Releasing…' : 'Confirm Release'}</button>
            <button type="button" className="secondary" onClick={onCancel} disabled={saving}>Cancel</button>
          </div>
        </form>
      )}
    </section>
  )
}
