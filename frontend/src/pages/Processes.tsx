import { useEffect, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { DataTable } from '../components/DataTable'
import { PageHeader, RowMenu, StatusPill, type Tone } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { Confirm, ErrorBox, Loading, type Ask } from './pageBits'

interface Process {
  job: string
  pid: string
  username: string
  namespace: string
  routine: string
  state: string
  elapsedTime: string
  commands: string
  globals: string
}

export interface ProcessDetail extends Process {
  clientName: string
  exeName: string
  clientIP: string
  osUsername: string
  parentPid: string
  cpuTime: string
  canBeTerminated: string
}

/// RUN/RUNW = executing; HANG/EVTW/etc. = waiting (neutral); anything with an error-ish state stays neutral.
const stateTone = (s: string): Tone => (/^RUN/.test(s) ? 'success' : /SUSP|ERR/.test(s) ? 'warning' : 'neutral')

/// Terminate confirm shared by the list menu and the detail page: RESJOB checkbox (on by default), then `done`.
export function terminateAsk(row: { job: string; pid: string; username: string; routine: string }, done: () => void): Ask {
  let resjob = true
  return {
    title: `Terminate job #${row.job}?`,
    body: (
      <>
        Process <span className="mono">{row.pid}</span> ({row.username || 'no user'}, <span className="mono">{row.routine || 'no routine'}</span>) will be stopped
        immediately and any work it is doing is lost. This cannot be undone.
        <label style={{ display: 'flex', gap: 8, alignItems: 'center', marginTop: 12 }}>
          <input type="checkbox" defaultChecked onChange={(e) => (resjob = e.target.checked)} />
          Terminate with RESJOB error
        </label>
      </>
    ),
    label: 'Terminate process',
    run: async () => {
      await apiFetch(`/processes/${encodeURIComponent(row.job)}/terminate`, { method: 'POST', body: JSON.stringify({ resjob }) })
      done()
    },
  }
}

/// Calls `load` every `ms` unless `paused()`; cleared on unmount.
export function useAutoRefresh(load: () => void, paused: () => boolean, ms = 5000) {
  const latest = useRef({ load, paused })
  latest.current = { load, paused }
  useEffect(() => {
    const t = setInterval(() => !latest.current.paused() && latest.current.load(), ms)
    return () => clearInterval(t)
  }, [ms])
}

/// System Operations → Processes. Live runtime state, auto-refreshed; a job opens its own page (ProcessDetail).
export function ProcessesPage() {
  const lockOperate = useLock('HCMP_Operate')
  const navigate = useNavigate()
  const [rows, setRows] = useState<Process[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
  const askOpen = useRef(false)
  askOpen.current = !!ask

  // Keeps the last good rows on failure and has no loading state, so a refresh never flashes.
  const load = () => {
    apiFetch<Process[]>('/processes')
      .then((r) => {
        setRows(r)
        setError(null)
      })
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])
  useAutoRefresh(load, () => askOpen.current)

  const open = (row: Process) => navigate(`/processes/${encodeURIComponent(row.job)}`)

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Processes"
        title="Processes"
        description={rows ? `${rows.length} processes running on this instance, refreshed every 5 seconds. Select a job number for details.` : 'Live view of the jobs running on this instance.'}
        actions={
          <button className="btn" onClick={load}>
            Refresh
          </button>
        }
      />

      <ErrorBox text={error && `Could not reach the HCMP API: ${error}`} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            {
              key: 'job',
              label: 'Job#',
              mono: true,
              render: (r) => (
                <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => open(r)} aria-label={`Details for job ${r.job}`}>
                  {r.job}
                </button>
              ),
              text: (r) => r.job,
            },
            { key: 'pid', label: 'Pid', mono: true },
            { key: 'username', label: 'Username' },
            { key: 'namespace', label: 'Namespace', mono: true },
            { key: 'routine', label: 'Routine', mono: true },
            { key: 'state', label: 'State', render: (r) => <StatusPill tone={stateTone(r.state)}>{r.state}</StatusPill> },
            { key: 'globals', label: 'Globals', mono: true },
            { key: 'commands', label: 'Commands', mono: true },
            { key: 'elapsedTime', label: 'Elapsed', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => r.job}
          renderActions={(row) => (
            <RowMenu label={`Actions for job ${row.job}`}>
              <button role="menuitem" onClick={() => open(row)}>
                Details
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setAsk(terminateAsk(row, load))} {...lockOperate}>
                Terminate…
              </button>
            </RowMenu>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}
