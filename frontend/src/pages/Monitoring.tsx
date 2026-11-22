import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { apiFetch } from '../lib/apiClient'

interface TxnRow {
  pid: string
  seconds: string
}

interface Transactions {
  systemMonitorRunning: boolean
  local: TxnRow[]
  ecp: TxnRow[]
}

interface Dashboard {
  systemMonitorRunning: boolean
  metrics: Record<string, string | number>
}

const METRIC_LABELS: Record<string, string> = {
  ApplicationErrors: 'Application Errors',
  CacheEfficiency: 'Cache Efficiency',
  CSPSessions: 'Web Sessions',
  DatabaseSpace: 'Database Space',
  ECPClients: 'ECP Clients',
  ECPServers: 'ECP Servers',
  GlobalRefsPerSecond: 'Global References/sec',
  JournalSpace: 'Journal Space',
  LastBackup: 'Last Backup',
  LockTable: 'Lock Table',
  Paging: 'Paging',
  Processes: 'Processes',
  SeriousAlerts: 'Serious Alerts',
  ShadowConnections: 'Shadow Connections',
  Shadows: 'Shadows',
  SMHState: 'Shared Memory Heap',
  WriteDaemon: 'Write Daemon',
}

/// System Operations → System Monitor. Dashboard tab: the top-level status System Monitor keeps
/// per subsystem (^IRIS.Temp.SysMetrics). Transactions tab: top 5 longest-running local/ECP
/// transactions — turned out to be what the real portal's own "Transactions" page actually shows
/// (confirmed by reading its DrawHTML method), not an in-doubt/two-phase-commit viewer. Both need
/// System Monitor running to have data.
export function MonitoringPage() {
  const [tab, setTab] = useState<'dashboard' | 'transactions'>('dashboard')
  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Operations / System Monitor</div>
      <h1 style={{ fontSize: 24, marginBottom: 6 }}>System Monitor</h1>
      <div style={{ display: 'flex', gap: 8, marginBottom: 16 }}>
        <button className={tab === 'dashboard' ? 'btn btn-primary' : 'btn'} onClick={() => setTab('dashboard')}>
          Dashboard
        </button>
        <button className={tab === 'transactions' ? 'btn btn-primary' : 'btn'} onClick={() => setTab('transactions')}>
          Transactions
        </button>
      </div>
      {tab === 'dashboard' ? <DashboardTab /> : <TransactionsTab />}
    </>
  )
}

function DashboardTab() {
  const [data, setData] = useState<Dashboard | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    apiFetch<Dashboard>('/monitoring/dashboard')
      .then(setData)
      .catch((err: Error) => setError(err.message))
  }, [])

  if (error) {
    return (
      <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
        <InfoIcon />
        <span>{error}</span>
      </div>
    )
  }
  if (!data) {
    return (
      <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
        Loading…
      </div>
    )
  }
  if (!data.systemMonitorRunning) {
    return (
      <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
        <InfoIcon />
        <span>Dashboard data not available because System Monitor is not running.</span>
      </div>
    )
  }

  return (
    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(220px, 1fr))', gap: 12 }}>
      {Object.entries(data.metrics).map(([key, value]) => (
        <div key={key} className="card" style={{ padding: 14 }}>
          <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>{METRIC_LABELS[key] ?? key}</div>
          <MetricValue value={value} />
        </div>
      ))}
    </div>
  )
}

function MetricValue({ value }: { value: string | number }) {
  if (value === 'OK') {
    return (
      <span className="badge badge-accent">
        <span className="dot" />
        OK
      </span>
    )
  }
  if (value === 'Warning' || value === 'Troubled') {
    return <span style={{ color: 'var(--danger)', fontWeight: 500 }}>{value}</span>
  }
  return <span style={{ fontSize: 15 }}>{value === '' ? '—' : String(value)}</span>
}

function TransactionsTab() {
  const [data, setData] = useState<Transactions | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    apiFetch<Transactions>('/monitoring/transactions')
      .then(setData)
      .catch((err: Error) => setError(err.message))
  }, [])

  if (error) {
    return (
      <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
        <InfoIcon />
        <span>{error}</span>
      </div>
    )
  }
  if (!data) {
    return (
      <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
        Loading…
      </div>
    )
  }
  if (!data.systemMonitorRunning) {
    return (
      <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
        <InfoIcon />
        <span>Transaction data not available because System Monitor is not running.</span>
      </div>
    )
  }

  return (
    <>
      <h2 style={{ fontSize: 14, fontWeight: 600, margin: '0 0 8px' }}>Top 5 Local Transactions</h2>
      {data.local.length === 0 ? (
        <p style={{ fontSize: 13, color: 'var(--text-dim)' }}>There are no open local transactions.</p>
      ) : (
        <DataTable
          columns={[
            { key: 'pid', label: 'Process ID', mono: true },
            { key: 'seconds', label: 'Seconds' },
          ]}
          rows={data.local}
          rowKey={(r) => r.pid}
        />
      )}

      <h2 style={{ fontSize: 14, fontWeight: 600, margin: '16px 0 8px' }}>Top 5 Remote (ECP) Transactions</h2>
      {data.ecp.length === 0 ? (
        <p style={{ fontSize: 13, color: 'var(--text-dim)' }}>There are no open remote transactions.</p>
      ) : (
        <DataTable
          columns={[
            { key: 'pid', label: 'Process ID', mono: true },
            { key: 'seconds', label: 'Seconds' },
          ]}
          rows={data.ecp}
          rowKey={(r) => r.pid}
        />
      )}
    </>
  )
}
