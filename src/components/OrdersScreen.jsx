import { Fragment, useEffect, useState } from 'react'
import { listOrderItems, listProductionOrders } from '../api'
import { customers, fmtDate, toneFor } from '../format'
import ReleasePanel from './ReleasePanel'

const STATUSES = ['All', 'Planned', 'Released', 'In Progress', 'Completed']

// S1 — Production Orders
export default function OrdersScreen({ onOpenItem, onNotice, onError }) {
  const [orders, setOrders] = useState(null)
  const [search, setSearch] = useState('')
  const [status, setStatus] = useState('All')
  const [releasing, setReleasing] = useState(null) // PO id shown in S2
  const [openPo, setOpenPo] = useState(null)       // PO whose units are listed
  const [units, setUnits] = useState([])

  async function refresh() {
    try {
      setOrders(await listProductionOrders())
    } catch (e) {
      onError(e.message)
    }
  }
  useEffect(() => { refresh() }, []) // eslint-disable-line react-hooks/exhaustive-deps

  async function toggleUnits(poId) {
    if (openPo === poId) { setOpenPo(null); return }
    try {
      setUnits(await listOrderItems(poId))
      setOpenPo(poId)
    } catch (e) {
      onError(e.message)
    }
  }

  async function released(result) {
    setReleasing(null)
    await refresh()
    onNotice(`Production order ${result.production_order_id} released — ${result.units_created} units created ` +
      `(${result.first_item} to ${result.last_item}).`)
  }

  const term = search.trim().toLowerCase()
  const shown = (orders ?? []).filter((o) =>
    (status === 'All' || o.order_status === status) &&
    (!term || [o.production_order_id, o.item_code, o.item_name, ...o.sales_orders.map((s) => s.customer_name)]
      .some((v) => v.toLowerCase().includes(term))))

  return (
    <>
      {releasing && (
        <ReleasePanel poId={releasing} onDone={released} onCancel={() => setReleasing(null)} onError={onError} />
      )}

      <section className="card" aria-labelledby="orders-h">
        <div className="card-head">
          <h2 id="orders-h">Production Orders</h2>
          <button className="secondary" onClick={refresh}>Reload from database</button>
        </div>

        <div className="row filters">
          <div className="field grow">
            <label htmlFor="po-search">Search</label>
            <input id="po-search" value={search} onChange={(e) => setSearch(e.target.value)}
              placeholder="Order, product or customer" autoComplete="off" />
          </div>
          <div className="field">
            <label htmlFor="po-status">Status</label>
            <select id="po-status" value={status} onChange={(e) => setStatus(e.target.value)}>
              {STATUSES.map((s) => <option key={s}>{s}</option>)}
            </select>
          </div>
        </div>

        {orders === null ? <p className="hint">Loading orders…</p> : (
          <div className="table-wrap">
            <table>
              <caption className="sr-only">Production orders</caption>
              <thead>
                <tr>
                  <th scope="col">Order</th>
                  <th scope="col">Product</th>
                  <th scope="col">Rev</th>
                  <th scope="col">Sales order / customer</th>
                  <th scope="col" className="num">Planned</th>
                  <th scope="col" className="num">Released</th>
                  <th scope="col" className="num">Completed</th>
                  <th scope="col" className="num">Remaining</th>
                  <th scope="col">Release date</th>
                  <th scope="col">Status</th>
                  <th scope="col"><span className="sr-only">Actions</span></th>
                </tr>
              </thead>
              <tbody>
                {shown.length === 0 && (
                  <tr><td colSpan="11" className="hint">No orders match your search.</td></tr>
                )}
                {shown.map((o) => (
                  <Fragment key={o.production_order_id}>
                    <tr>
                      <td><strong>{o.production_order_id}</strong></td>
                      <td>{o.item_code} — {o.item_name}</td>
                      <td>{o.revision_no}</td>
                      <td>{customers(o.sales_orders)}</td>
                      <td className="num">{o.quantity_planned}</td>
                      <td className="num">{o.units_released}</td>
                      <td className="num">{o.units_completed}</td>
                      <td className="num">{Math.max(o.quantity_planned - o.units_completed, 0)}</td>
                      <td>{fmtDate(o.release_date)}</td>
                      <td><span className={`badge ${toneFor(o.order_status)}`}>{o.order_status}</span></td>
                      <td className="actions">
                        {o.order_status === 'Planned' ? (
                          <button className="small" aria-label={`Release production order ${o.production_order_id}`}
                            onClick={() => setReleasing(o.production_order_id)}>Release</button>
                        ) : (
                          <button className="small secondary" aria-expanded={openPo === o.production_order_id}
                            aria-label={`${openPo === o.production_order_id ? 'Hide' : 'Show'} units for ${o.production_order_id}`}
                            onClick={() => toggleUnits(o.production_order_id)}>
                            {openPo === o.production_order_id ? 'Hide units' : 'Units'}
                          </button>
                        )}
                      </td>
                    </tr>
                    {openPo === o.production_order_id && (
                      <tr className="sub">
                        <td colSpan="11">
                          <ul className="units">
                            {units.map((u) => (
                              <li key={u.production_item_id}>
                                <button className="link" onClick={() => onOpenItem(u.production_item_id)}>
                                  {u.production_item_id}
                                </button>
                                <span className={`badge ${toneFor(u.item_status)}`}>{u.item_status}</span>
                              </li>
                            ))}
                          </ul>
                        </td>
                      </tr>
                    )}
                  </Fragment>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </>
  )
}
