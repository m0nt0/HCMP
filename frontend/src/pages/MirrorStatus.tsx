import { InfoIcon, MirrorIcon } from '../components/icons'
import { useMirrorStatus } from '../lib/useMirrorStatus'

/// Mirror → Status (doc/plan.md §7). This page genuinely reflects live data from
/// GET /mirror/status — on the Community Edition discovery container it will correctly render
/// the "not a member" state, since mirroring is license-blocked there (Phase 0 finding).
export function MirrorStatusPage() {
  const mirror = useMirrorStatus()

  return (
    <>
      <div>
        <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>
          Mirror / Status
        </div>
        <h1 style={{ fontSize: 24 }}>Mirror Status</h1>
        <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>
          Quick view of this instance's mirror membership and its other members. Manage the mirror under Monitor and Setup. Nothing on
          this page is ever changed by IMPHC's config-sync feature.
        </p>
      </div>

      {mirror.status === 'loading' && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}

      {mirror.status === 'error' && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>Could not reach the IMPHC API: {mirror.error}</span>
        </div>
      )}

      {mirror.status === 'ready' && !mirror.data.isMember && (
        <div className="card" style={{ padding: 24, display: 'flex', gap: 14, alignItems: 'flex-start' }}>
          <div className="cardicon">
            <MirrorIcon />
          </div>
          <div>
            <div style={{ fontSize: 14, fontWeight: 500, marginBottom: 4 }}>
              This instance is not a mirror member
            </div>
            <p style={{ margin: 0, fontSize: 13, color: 'var(--text-dim)', maxWidth: 560 }}>
              No mirror is configured on <span className="mono">{location.hostname}</span>. Note
              also that InterSystems IRIS Community Edition cannot enable mirroring at all — this
              was confirmed empirically in Phase 0 (enabling <span className="mono">%Service_Mirror</span>{' '}
              fails with <span className="mono">ERROR #2099</span>). See doc/portal-inventory.md.
            </p>
          </div>
        </div>
      )}

      {mirror.status === 'ready' && mirror.data.isMember && (
        <>
          <div className="card" style={{ padding: 18, display: 'flex', gap: 32, alignItems: 'center' }}>
            <Field label="Mirror name" value={mirror.data.mirrorName} mono />
            <Field label="Encryption" value={mirror.data.useSSL ? 'SSL/TLS' : 'None'} />
            <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
              <span style={{ fontSize: 11, color: 'var(--text-faint)', textTransform: 'uppercase', letterSpacing: '.04em' }}>
                This node's role
              </span>
              <span className="badge badge-accent" style={{ width: 'fit-content' }}>
                <span className="dot" />
                {mirror.data.role.toUpperCase()}
              </span>
            </div>
          </div>

          <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
            <div style={{ padding: '16px 18px 0', fontSize: 13.5, fontWeight: 500 }}>Members</div>
            <div className="table-scroll">
            <table style={{ marginTop: 8 }}>
              <thead>
                <tr>
                  <th>Node</th>
                  <th>Role</th>
                  <th>Status</th>
                  <th>Journal latency</th>
                  <th>Database latency</th>
                </tr>
              </thead>
              <tbody>
                {mirror.data.members.map((m) => (
                  <tr key={m.name}>
                    <td className="mono">{m.name}</td>
                    <td>{m.role}</td>
                    <td>
                      <span className="badge">{m.status}</span>
                    </td>
                    <td className="mono">{m.journalLatency}</td>
                    <td className="mono">{m.databaseLatency}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            </div>
          </div>
        </>
      )}
    </>
  )
}

function Field({ label, value, mono }: { label: string; value: string; mono?: boolean }) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
      <span style={{ fontSize: 11, color: 'var(--text-faint)', textTransform: 'uppercase', letterSpacing: '.04em' }}>
        {label}
      </span>
      <span className={mono ? 'mono' : undefined} style={{ fontSize: 14 }}>
        {value}
      </span>
    </div>
  )
}
