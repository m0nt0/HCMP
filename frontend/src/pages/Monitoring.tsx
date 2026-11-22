import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, StatusPill, type Tone } from '../components/ui'
import { ErrorBox, H2, Loading, Tabs } from './pageBits'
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
      <PageHeader
        breadcrumb="System Operations / System Monitor"
        title="System Monitor"
        description="Health of each subsystem as reported by System Monitor, and the longest-running open transactions."
        actions={
          <Tabs
            value={tab}
            onChange={setTab}
            items={[
              ['dashboard', 'Dashboard'],
              ['transactions', 'Transactions'],
            ]}
          />
        }
      />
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
    return <ErrorBox text={error} />
  }
  if (!data) {
    return <Loading />
  }
  if (!data.systemMonitorRunning) {
    return <ErrorBox text="Dashboard data not available because System Monitor is not running." />
  }

  return (
    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(220px, 1fr))', gap: 12 }}>
      {Object.entries(data.metrics).map(([key, value]) => (
        <div key={key} className="card" style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 8 }}>
          <div className="dim" style={{ fontSize: 14 }}>{METRIC_LABELS[key] ?? key}</div>
          <MetricValue value={value} />
        </div>
      ))}
    </div>
  )
}

const TONES: Record<string, Tone> = { OK: 'success', Warning: 'warning', Troubled: 'danger' }

function MetricValue({ value }: { value: string | number }) {
  const tone = TONES[String(value)]
  if (tone) return <StatusPill tone={tone}>{String(value)}</StatusPill>
  return <span className="mono" style={{ fontSize: 18, overflowWrap: 'anywhere' }}>{value === '' ? '—' : Number.isFinite(Number(value)) ? String(Math.round(Number(value) * 100) / 100) : String(value)}</span>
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
    return <ErrorBox text={error} />
  }
  if (!data) {
    return <Loading />
  }
  if (!data.systemMonitorRunning) {
    return <ErrorBox text="Transaction data not available because System Monitor is not running." />
  }

  return (
    <>
      <H2>Top 5 local transactions</H2>
      {data.local.length === 0 ? (
        <p className="dim" style={{ margin: 0 }}>There are no open local transactions.</p>
      ) : (
        <DataTable
          columns={[
            { key: 'pid', label: 'Process ID', mono: true },
            { key: 'seconds', label: 'Seconds', mono: true },
          ]}
          rows={data.local}
          rowKey={(r) => r.pid}
        />
      )}

      <H2>Top 5 remote (ECP) transactions</H2>
      {data.ecp.length === 0 ? (
        <p className="dim" style={{ margin: 0 }}>There are no open remote transactions.</p>
      ) : (
        <DataTable
          columns={[
            { key: 'pid', label: 'Process ID', mono: true },
            { key: 'seconds', label: 'Seconds', mono: true },
          ]}
          rows={data.ecp}
          rowKey={(r) => r.pid}
        />
      )}
    </>
  )
}
