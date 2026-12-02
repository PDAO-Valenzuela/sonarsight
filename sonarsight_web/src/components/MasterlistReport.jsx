import { formatDateTime, formatItemsLine, itemsQuantity, reportingPeriod, summarizeIncidents } from '../lib/counterfeitIncidents';

export default function MasterlistReport({ incidents = [] }) {
  const stats = summarizeIncidents(incidents);
  const period = reportingPeriod(incidents);
  const pieces = incidents.reduce((sum, row) => sum + itemsQuantity(row.items || []), 0);

  return (
    <div className="print-sheet bg-white p-6 text-slate-900">
      <div className="print-banner">
        <p className="city-line">Republic of the Philippines</p>
        <p className="print-lgu">CITY GOVERNMENT OF VALENZUELA</p>
        <p className="print-office">Persons with Disability Affairs Office (PDAO)</p>
        <p className="subtitle">PDAO Periodic Counterfeit Incident Masterlist &amp; Transmittal Report</p>
      </div>
      <p className="print-period">Reporting Period: {period.start} — {period.end}</p>
      <div className="print-stats">
        <div><strong>{stats.total}</strong><span>Incidents</span></div>
        <div><strong>{pieces}</strong><span>Questioned pieces</span></div>
        <div><strong>{stats.triage}</strong><span>Pending</span></div>
        <div><strong>{stats.field}</strong><span>In Review</span></div>
        <div><strong>{stats.resolved}</strong><span>Closed</span></div>
        <div><strong>{stats.surrendered}</strong><span>Counterfeit findings</span></div>
      </div>
      <table className="print-master-table">
        <thead>
          <tr>
            <th>Case ID</th>
            <th>Date</th>
            <th>Denominations</th>
            <th>Quantity</th>
            <th>Barangay</th>
            <th>Venue</th>
            <th>Finding</th>
            <th>Assigned Officer</th>
          </tr>
        </thead>
        <tbody>
          {incidents.map((row) => {
            const { date } = formatDateTime(row.created_at);
            const items = row.items || [];
            return (
              <tr key={row.id}>
                <td>{row.case_number}</td>
                <td>{date}</td>
                <td>{formatItemsLine(items)}</td>
                <td>{itemsQuantity(items)}</td>
                <td>{row.barangay}</td>
                <td>{row.venue_type}</td>
                <td>{row.finding || '—'}</td>
                <td>{row.assigned_officer || '—'}</td>
              </tr>
            );
          })}
        </tbody>
      </table>
      <div className="print-signs">
        <div className="sign"><div className="line">PDAO Endorsing Officer / Date</div></div>
        <div className="sign"><div className="line">Receiving BSP / Bank Cash Representative / Date</div></div>
      </div>
    </div>
  );
}
