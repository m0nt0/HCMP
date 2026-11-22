import { useEffect, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { apiFetch } from '../lib/apiClient'
import { PageHeader, StatusPill, type Tone } from '../components/ui'
import { useLicense } from '../lib/license'
import { daysToExpiry, isEnabled } from '../lib/licenseGate'
import { useMirrorStatus } from '../lib/useMirrorStatus'
import { isYes } from './pageUtil'
import { useTarget } from '../lib/target'

interface Health {
  status: string
  app: string
  version: string
  hcmpVersion?: string
  instanceName?: string
}

interface Db {
  name: string
  mounted: string
  server: string
}

const QUICK: [string, string][] = [
  ['/users', 'Users'],
  ['/namespaces', 'Namespaces'],
  ['/processes', 'Processes'],
  ['/sql', 'Run SQL'],
  ['/monitoring', 'System Monitor'],
  ['/system-logs', 'System Logs'],
]

/// Overview built only from this instance's own APIs: /health, /license/features, /databases, /mirror/status.
export function HomePage() {
  const [health, setHealth] = useState<Health | 'loading' | 'error'>('loading')
  const [dbs, setDbs] = useState<Db[] | null>(null)
  const license = useLicense()
  const mirror = useMirrorStatus()
  const { selected } = useTarget()
  // the instance this page describes: the browser's host only when managing this instance
  const where = selected ? `${selected.hostname}:${selected.webServerPort}` : location.host

  useEffect(() => {
    apiFetch<Health>('/health')
      .then(setHealth)
      .catch(() => setHealth('error'))
    apiFetch<Db[]>('/databases')
      .then(setDbs)
      .catch(() => setDbs([]))
  }, [])

  const ok = typeof health === 'object'
  const days = daysToExpiry(license)
  const licTone: Tone = !license ? 'neutral' : !license.valid || (days !== null && days < 0) ? 'danger' : days !== null && days <= 30 ? 'warning' : 'success'
  const licText = !license
    ? 'Unknown'
    : days !== null && days < 0
      ? 'Expired'
      : !license.valid
        ? 'Not valid'
        : days !== null && days <= 30
          ? `Expires in ${days} ${days === 1 ? 'day' : 'days'}`
          : 'Valid'
  const local = dbs?.filter((d) => !d.server) ?? []
  const mounted = local.filter((d) => isYes(d.mounted)).length

  return (
    <>
      <PageHeader
        breadcrumb="Overview"
        title={health === 'loading' ? 'Connecting…' : ok ? health.app : 'HCMP'}
        description="Status of this InterSystems IRIS instance and shortcuts to common tasks."
      />

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(260px, 1fr))', gap: 16 }}>
        <Tile title="Instance" to="/system-logs" cta="System logs">
          {health === 'error' ? (
            <StatusPill tone="danger">API unreachable</StatusPill>
          ) : (
            <>
              <StatusPill tone={ok ? 'success' : 'neutral'}>{ok ? 'API reachable' : 'Connecting'}</StatusPill>
              {ok && <Big>{health.instanceName || 'IRIS'}</Big>}
              {ok && <span style={{ fontSize: 14 }}>{/\d{4}\.\d+ \(Build \w+\)/.exec(health.version)?.[0] ?? health.version}</span>}
              {ok && health.hcmpVersion && <span className="dim" style={{ fontSize: 14 }}>HCMP {health.hcmpVersion}</span>}
              <span className="dim mono" style={{ fontSize: 13, overflowWrap: 'anywhere' }}>{where}</span>
            </>
          )}
        </Tile>

        {isEnabled(license, 'mirror') && (
          <Tile title="Mirror" to="/mirror/monitor" cta="Open monitor">
            {mirror.status === 'loading' && <span className="dim">Loading…</span>}
            {mirror.status === 'error' && <StatusPill tone="danger">Unavailable</StatusPill>}
            {mirror.status === 'ready' && !mirror.data.isMember && <StatusPill tone="neutral">Not a mirror member</StatusPill>}
            {mirror.status === 'ready' && mirror.data.isMember && (
              <MirrorSummary name={mirror.data.mirrorName} role={mirror.data.role} members={mirror.data.members} />
            )}
          </Tile>
        )}

        <Tile title="License" to="/licensing" cta="Licensing">
          <StatusPill tone={licTone}>{licText}</StatusPill>
          {license && <Big>{license.community ? 'Community' : license.product}</Big>}
          {license?.expirationDate && <span className="dim" style={{ fontSize: 14 }}>Expires {license.expirationDate}</span>}
        </Tile>

        <Tile title="Databases" to="/databases" cta="Local databases">
          {!dbs ? (
            <span className="dim">Loading…</span>
          ) : (
            <>
              <Big>{local.length}</Big>
              <StatusPill tone={mounted === local.length ? 'success' : 'warning'}>
                {mounted} of {local.length} mounted
              </StatusPill>
              {dbs.length > local.length && <span className="dim" style={{ fontSize: 14 }}>{dbs.length - local.length} remote (ECP)</span>}
            </>
          )}
        </Tile>
      </div>

      <section aria-label="Quick links" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <h2 style={{ fontSize: 18 }}>Quick links</h2>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10 }}>
          {QUICK.map(([to, label]) => (
            <Link key={to} to={to} className="btn">
              {label}
            </Link>
          ))}
        </div>
      </section>
    </>
  )
}

const Big = ({ children }: { children: ReactNode }) => (
  <span className="mono" style={{ fontSize: 20, fontWeight: 500, overflowWrap: 'anywhere' }}>
    {children}
  </span>
)

function Tile({ title, to, cta, children }: { title: string; to: string; cta: string; children: ReactNode }) {
  return (
    <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 10, alignItems: 'flex-start' }}>
      <h2 className="dim" style={{ fontSize: 14, fontWeight: 500, fontFamily: 'var(--sans)' }}>{title}</h2>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 8, alignItems: 'flex-start', flex: 1, minWidth: 0 }}>{children}</div>
      <Link to={to} style={{ fontSize: 14, color: 'var(--accent-text)' }}>
        {cta} →
      </Link>
    </div>
  )
}

function MirrorSummary({ name, role, members }: { name: string; role: string; members: { status: string }[] }) {
  const healthy = members.filter((m) => /primary|backup|connected|active|async/i.test(m.status)).length
  return (
    <>
      <StatusPill tone={healthy === members.length ? 'success' : 'warning'}>
        {healthy} of {members.length} members healthy
      </StatusPill>
      <Big>{name}</Big>
      <span className="dim" style={{ fontSize: 14 }}>This node: {role}</span>
    </>
  )
}
