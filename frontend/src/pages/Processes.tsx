import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface Process {
  job: string
  pid: string
  username: string
  namespace: string
  routine: string
  state: string
  elapsedTime: string
}

interface ProcessDetail extends Process {
  commands: string
  globals: string
  clientName: string
  exeName: string
  clientIP: string
  osUsername: string
  parentPid: string
  cpuTime: string
  canBeTerminated: string
}

/// System Operations → Processes. List is live runtime state (read-only); Get/Terminate add the
/// detail drill-down and kill action the stock portal has (doc/plan.md M9).
export function ProcessesPage() {
  const lockOperate = useLock('IMPHC_Operate')
  const [rows, setRows] = useState<Process[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [detail, setDetail] = useState<ProcessDetail | null>(null)

  const load = () => {
    apiFetch<Process[]>('/processes')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])

  const openDetail = async (row: Process) => {
    try {
      setDetail(await apiFetch<ProcessDetail>(`/processes/${encodeURIComponent(row.job)}`))
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  const terminate = async (row: Process) => {
    if (!confirm(`Terminate job #${row.job} (PID ${row.pid})? This cannot be undone.`)) return
    try {
      await apiFetch(`/processes/${encodeURIComponent(row.job)}/terminate`, { method: 'POST' })
      setDetail(null)
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Operations / Processes</div>
      <h1 style={{ fontSize: 24, marginBottom: 16 }}>Processes</h1>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>Could not reach the IMPHC API: {error}</span>
        </div>
      )}
      {!rows && !error && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}
      {rows && (
        <DataTable
          columns={[
            { key: 'job', label: 'Job#', mono: true },
            { key: 'pid', label: 'Pid', mono: true },
            { key: 'username', label: 'Username' },
            { key: 'namespace', label: 'Namespace', mono: true },
            { key: 'routine', label: 'Routine', mono: true },
            { key: 'state', label: 'State' },
            { key: 'elapsedTime', label: 'Elapsed', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => r.job}
          renderActions={(row) => (
            <button className="btn" style={{ padding: '4px 10px', fontSize: 12 }} onClick={() => openDetail(row)}>
              Details
            </button>
          )}
        />
      )}

      {detail && (
        <Modal title={`Process #${detail.job} (PID ${detail.pid})`} onClose={() => setDetail(null)}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 6, fontSize: 13 }}>
            <Row label="Username" value={detail.username} />
            <Row label="OS Username" value={detail.osUsername} />
            <Row label="Namespace" value={detail.namespace} />
            <Row label="Routine" value={detail.routine} />
            <Row label="State" value={detail.state} />
            <Row label="Client Name" value={detail.clientName} />
            <Row label="Client IP" value={detail.clientIP} />
            <Row label="EXE Name" value={detail.exeName} />
            <Row label="Parent PID" value={detail.parentPid} />
            <Row label="CPU Time" value={detail.cpuTime} />
            <Row label="Elapsed" value={detail.elapsedTime} />
            <Row label="Commands" value={detail.commands} />
            <Row label="Globals" value={detail.globals} />
          </div>
          <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 16 }}>
            <button
              className="btn"
              style={{ color: 'var(--danger)' }}
              disabled={detail.canBeTerminated === '0'}
              onClick={() => terminate(detail)} {...lockOperate}
            >
              Terminate
            </button>
          </div>
        </Modal>
      )}
    </>
  )
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div style={{ display: 'flex', justifyContent: 'space-between', gap: 12 }}>
      <span style={{ color: 'var(--text-dim)' }}>{label}</span>
      <span className="mono">{value || '—'}</span>
    </div>
  )
}
