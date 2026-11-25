import { useEffect, useRef, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { Modal } from '../components/Modal'
import { PageHeader, RowMenu, StatusPill, type Tone } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { Confirm, ErrorBox, Loading, type Ask } from './pageBits'
import { errText } from './pageUtil'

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

/// RUN/RUNW = executing; HANG/EVTW/etc. = waiting (neutral); anything with an error-ish state stays neutral.
const stateTone = (s: string): Tone => (/^RUN/.test(s) ? 'success' : /SUSP|ERR/.test(s) ? 'warning' : 'neutral')

/// System Operations → Processes. List is live runtime state (read-only); Get/Terminate add the
/// detail drill-down and kill action the stock portal has (doc/plan.md M9).
export function ProcessesPage() {
  const lockOperate = useLock('HCMP_Operate')
  const [rows, setRows] = useState<Process[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [detail, setDetail] = useState<ProcessDetail | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
  const [vars, setVars] = useState<{ job: string; rows: { name: string; value: string }[] } | null>(null)
  const resjob = useRef(true)

  const load = () => {
    apiFetch<Process[]>('/processes')
      .then((r) => {
        setRows(r)
        setError(null)
      })
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])

  const openDetail = async (row: Process) => {
    try {
      setDetail(await apiFetch<ProcessDetail>(`/processes/${encodeURIComponent(row.job)}`))
    } catch (err) {
      setError(errText(err))
    }
  }

  const showVariables = async (row: Process) => {
    try {
      setVars({ job: row.job, rows: await apiFetch(`/processes/${encodeURIComponent(row.job)}/variables`) })
    } catch (err) {
      setError(errText(err))
    }
  }

  const terminate = (row: Process) => {
    setDetail(null)
    resjob.current = true
    setAsk({
      title: `Terminate job #${row.job}?`,
      body: (
        <>
          Process <span className="mono">{row.pid}</span> ({row.username || 'no user'}, <span className="mono">{row.routine || 'no routine'}</span>) will be stopped
          immediately and any work it is doing is lost. This cannot be undone.
          <label style={{ display: 'flex', gap: 8, alignItems: 'center', marginTop: 12 }}>
            <input type="checkbox" defaultChecked onChange={(e) => (resjob.current = e.target.checked)} />
            Terminate with RESJOB error
          </label>
        </>
      ),
      label: 'Terminate process',
      run: async () => {
        await apiFetch(`/processes/${encodeURIComponent(row.job)}/terminate`, { method: 'POST', body: JSON.stringify({ resjob: resjob.current }) })
        load()
      },
    })
  }

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Processes"
        title="Processes"
        description={rows ? `${rows.length} processes running on this instance. Select a job number for details.` : 'Live view of the jobs running on this instance.'}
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
                <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => openDetail(r)} aria-label={`Details for job ${r.job}`}>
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
            { key: 'elapsedTime', label: 'Elapsed', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => r.job}
          renderActions={(row) => (
            <RowMenu label={`Actions for job ${row.job}`}>
              <button role="menuitem" onClick={() => openDetail(row)}>
                Details
              </button>
              <button role="menuitem" onClick={() => showVariables(row)} {...lockOperate}>
                Variables
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => terminate(row)} {...lockOperate}>
                Terminate…
              </button>
            </RowMenu>
          )}
        />
      )}

      {detail && (
        <Modal title={`Process #${detail.job} (PID ${detail.pid})`} onClose={() => setDetail(null)}>
          <dl style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '6px 16px', fontSize: 14, margin: 0 }}>
            {(
              [
                ['Username', detail.username],
                ['OS Username', detail.osUsername],
                ['Namespace', detail.namespace],
                ['Routine', detail.routine],
                ['State', detail.state],
                ['Client Name', detail.clientName],
                ['Client IP', detail.clientIP],
                ['EXE Name', detail.exeName],
                ['Parent PID', detail.parentPid],
                ['CPU Time', detail.cpuTime],
                ['Elapsed', detail.elapsedTime],
                ['Commands', detail.commands],
                ['Globals', detail.globals],
              ] as const
            ).map(([label, value]) => (
              <div key={label} style={{ display: 'contents' }}>
                <dt className="dim">{label}</dt>
                <dd className="mono" style={{ margin: 0, minWidth: 0, overflowWrap: 'anywhere' }}>
                  {value || '—'}
                </dd>
              </div>
            ))}
          </dl>
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 16 }}>
            <button className="btn" onClick={() => showVariables(detail)} {...lockOperate}>
              Variables
            </button>
            <button className="btn btn-danger" disabled={detail.canBeTerminated === '0'} onClick={() => terminate(detail)} {...lockOperate}>
              Terminate…
            </button>
          </div>
        </Modal>
      )}
      {vars && (
        <Modal title={`Variables of job #${vars.job}`} onClose={() => setVars(null)}>
          <DataTable columns={[{ key: 'name', label: 'Name', mono: true }, { key: 'value', label: 'Value', mono: true }]} rows={vars.rows} rowKey={(r) => r.name} />
        </Modal>
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}
