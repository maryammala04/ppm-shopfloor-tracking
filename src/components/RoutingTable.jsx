import { fmtTime, stepStatus } from '../format'

// S4 — Item Tracking: full history of the unit's routing (read only)
export default function RoutingTable({ item }) {
  return (
    <section className="card" aria-labelledby="route-h">
      <h2 id="route-h">Routing Rev {item.routing.revision_no} — history</h2>
      <div className="table-wrap">
        <table>
          <caption className="sr-only">Routing steps and recorded activity for {item.production_item_id}</caption>
          <thead>
            <tr>
              <th scope="col">Seq</th>
              <th scope="col">Operation</th>
              <th scope="col">Inspection</th>
              <th scope="col">Status</th>
              <th scope="col">Operator</th>
              <th scope="col">Started</th>
              <th scope="col">Completed</th>
              <th scope="col">Inspector</th>
              <th scope="col">Result</th>
              <th scope="col">Inspected at</th>
            </tr>
          </thead>
          <tbody>
            {item.steps.map((s) => {
              const st = stepStatus(s)
              const a = s.activity
              const i = s.inspection
              return (
                <tr key={s.routing_step_id}>
                  <td>{s.sequence_no}</td>
                  <td>{s.operation_id} {s.operation_name}</td>
                  <td>{s.requires_inspection ? 'Required' : '—'}</td>
                  <td><span className={`badge ${st.tone}`}>{st.label}</span></td>
                  <td>{a?.employee_name ?? '—'}</td>
                  <td>{fmtTime(a?.start_time)}</td>
                  <td>{fmtTime(a?.end_time)}</td>
                  <td>{i?.inspector_name ?? '—'}</td>
                  <td>
                    {i ? i.result : '—'}
                    {i?.defects?.length > 0 && (
                      <small className="defects"> ({i.defects.map((d) => `${d.defect_code} ${d.description}`).join(', ')})</small>
                    )}
                  </td>
                  <td>{fmtTime(i?.inspection_time)}</td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>
    </section>
  )
}
