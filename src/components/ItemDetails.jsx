import { customers, fmtDate, toneFor } from '../format'

// S4 — Item Tracking: header
export default function ItemDetails({ item, onRefresh, loading }) {
  const po = item.production_order
  return (
    <section className="card" aria-labelledby="details-h">
      <div className="card-head">
        <h2 id="details-h">
          Production Item {item.production_item_id}{' '}
          <span className={`badge ${toneFor(item.item_status)}`}>{item.item_status}</span>
        </h2>
        <button className="secondary" onClick={onRefresh} disabled={loading}>
          Reload from database
        </button>
      </div>
      <dl className="grid">
        <div><dt>Product</dt><dd>{item.item.item_code} — {item.item.item_name}</dd></div>
        <div><dt>Barcode</dt><dd>{item.barcode}</dd></div>
        <div><dt>Unit</dt><dd>{item.unit_no} of {po.quantity_planned}</dd></div>
        <div><dt>Production order</dt><dd>{po.production_order_id} ({po.order_status})</dd></div>
        <div><dt>Release date</dt><dd>{fmtDate(po.release_date)}</dd></div>
        <div><dt>Routing revision</dt><dd>Rev {item.routing.revision_no} ({item.routing.routing_status})</dd></div>
        <div className="span2"><dt>Customer demand</dt><dd>{customers(item.sales_orders)}</dd></div>
      </dl>
    </section>
  )
}
