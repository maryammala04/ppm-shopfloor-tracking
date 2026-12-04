import { useEffect, useState } from 'react'
import { isConfigured, listDefectCodes, listEmployees, lookupProductionItem } from './api'
import OrdersScreen from './components/OrdersScreen'
import ItemLookup from './components/ItemLookup'
import ItemDetails from './components/ItemDetails'
import CurrentStep from './components/CurrentStep'
import RoutingTable from './components/RoutingTable'

// Two tabs: S1/S2 (Production Orders + Release) and S3/S4 (Item Lookup + Item Tracking)
export default function App() {
  const [view, setView] = useState('orders')
  const [item, setItem] = useState(null)
  const [employees, setEmployees] = useState([])
  const [defectCodes, setDefectCodes] = useState([])
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('') // success confirmation

  useEffect(() => {
    if (!isConfigured) return
    Promise.all([listEmployees(), listDefectCodes()])
      .then(([e, d]) => { setEmployees(e); setDefectCodes(d) })
      .catch((e) => setError(e.message))
  }, [])

  const showError = (m) => { setNotice(''); setError(m) }
  const showNotice = (m) => { setError(''); setNotice(m) }

  function go(next) {
    setView(next)
    setError('')
    setNotice('')
  }

  // S3: fetch the unit (and its routing/activity) from the database
  async function load(idOrBarcode, { keepNotice = false } = {}) {
    setLoading(true)
    setError('')
    if (!keepNotice) setNotice('')
    try {
      const data = await lookupProductionItem(idOrBarcode)
      if (!data) {
        setItem(null)
        setError(`No production item found for "${idOrBarcode}". Check the ID or barcode and try again.`)
      } else {
        setItem(data)
      }
    } catch (e) {
      setItem(null)
      setError(e.message)
    } finally {
      setLoading(false)
    }
  }

  // Opened from the unit list on S1
  function openItem(id) {
    setView('item')
    load(id)
  }

  // Called by S4 actions only AFTER the database write succeeded
  async function handleSaved(message) {
    await load(item.production_item_id, { keepNotice: true }) // re-read from DB to prove it persisted
    showNotice(message)
  }

  return (
    <>
      <a className="skip" href="#main">Skip to main content</a>
      <header className="topbar">
        <div>
          <h1>PPM Shop-Floor Tracking</h1>
          <p>Pacific Precision Manufacturing · Group 2 · Shop-Floor Operations &amp; Tracking</p>
        </div>
        <nav aria-label="Screens" className="tabs">
          <button className={view === 'orders' ? 'tab active' : 'tab'} aria-current={view === 'orders' ? 'page' : undefined}
            onClick={() => go('orders')}>Production Orders</button>
          <button className={view === 'item' ? 'tab active' : 'tab'} aria-current={view === 'item' ? 'page' : undefined}
            onClick={() => go('item')}>Item Tracking</button>
        </nav>
      </header>

      <main id="main">
        {!isConfigured && (
          <div className="msg msg-error" role="alert">
            Database not connected. Copy <code>.env.example</code> to <code>.env.local</code>, add your
            Supabase URL and anon key, then restart <code>npm run dev</code>.
          </div>
        )}

        <div aria-live="polite">
          {error && <div className="msg msg-error" role="alert">{error}</div>}
          {notice && <div className="msg msg-ok" role="status">✓ {notice}</div>}
        </div>

        {view === 'orders' && isConfigured && (
          <OrdersScreen onOpenItem={openItem} onNotice={showNotice} onError={showError} />
        )}

        {view === 'item' && (
          <>
            <ItemLookup onLookup={(id) => load(id)} loading={loading} />
            {item && (
              <>
                <ItemDetails item={item} onRefresh={() => load(item.production_item_id)} loading={loading} />
                <CurrentStep item={item} employees={employees} defectCodes={defectCodes}
                  onSaved={handleSaved} onError={showError} />
                <RoutingTable item={item} />
              </>
            )}
          </>
        )}
      </main>
    </>
  )
}
