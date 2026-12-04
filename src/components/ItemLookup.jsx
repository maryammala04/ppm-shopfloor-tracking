import { useState } from 'react'

// S3 — Item Lookup (Production Item ID or barcode)
export default function ItemLookup({ onLookup, loading }) {
  const [id, setId] = useState('')
  const [touched, setTouched] = useState(false)
  const trimmed = id.trim().toUpperCase()

  function submit(e) {
    e.preventDefault()
    setTouched(true)
    if (trimmed) onLookup(trimmed)
  }

  return (
    <section className="card" aria-labelledby="lookup-h">
      <h2 id="lookup-h">Item Lookup</h2>
      <form onSubmit={submit} className="row" noValidate>
        <div className="field grow">
          <label htmlFor="item-id">Production Item ID or barcode</label>
          <input
            id="item-id"
            value={id}
            onChange={(e) => setId(e.target.value)}
            placeholder="e.g. PO2-203-001 or BC-PO2-203-001"
            autoComplete="off"
            aria-describedby="item-id-help"
            aria-invalid={touched && !trimmed}
          />
          <small id="item-id-help">
            {touched && !trimmed ? 'Enter a Production Item ID or barcode.' : 'Type or scan the label on the unit.'}
          </small>
        </div>
        <button type="submit" disabled={loading}>{loading ? 'Looking up…' : 'Look up'}</button>
      </form>
    </section>
  )
}
