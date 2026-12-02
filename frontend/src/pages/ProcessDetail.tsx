import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { DataTable } from '../components/DataTable'
import { PageHeader } from '../components/ui'
import { useLock } from '../lib/authz'
import { ApiError, apiFetch } from '../lib/apiClient'
import { Confirm, ErrorBox, Loading, type Ask } from './pageBits'
import { useAutoRefresh } from '../lib/useAutoRefresh'
import { terminateAsk, type ProcessDetail } from './Processes'

/// One process: info, local variables (HCMP_Operate) and Terminate. Auto-refreshed every 5 s without a loading flash.
export function ProcessDetailPage() {
  const { job = '' } = useParams()
  const lockOperate = useLock('HCMP_Operate')
  const canOperate = !lockOperate.disabled
  const navigate = useNavigate()
  const [info, setInfo] = useState<ProcessDetail | null>(null)
  const [vars, setVars] = useState<{ name: string; value: string }[] | null>(null)
  const [gone, setGone] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
  const askOpen = useRef(false)
  askOpen.current = !!ask
  const path = `/processes/${encodeURIComponent(job)}`

  const load = () => {
    apiFetch<ProcessDetail>(path)
      .then((r) => {
        setInfo(r)
        setError(null)
        if (canOperate) apiFetch<{ name: string; value: string }[]>(`${path}/variables`).then(setVars, () => {})
      })
      .catch((err: Error) => (err instanceof ApiError && err.status === 404 ? setGone(true) : setError(err.message)))
  }
  useEffect(load, [job, canOperate]) // eslint-disable-line react-hooks/exhaustive-deps
  useAutoRefresh(load, () => askOpen.current || gone)

  const back = <Link to="/processes">← Processes</Link>
  if (gone)
    return (
      <>
        <p>Process #{job} has ended.</p>
        {back}
      </>
    )

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Processes"
        title={`Process #${job}`}
        description={info && `PID ${info.pid}. Refreshes every 5 seconds.`}
        actions={
          <div style={{ display: 'flex', gap: 8 }}>
            <button className="btn" onClick={load}>
              Refresh
            </button>
            <button className="btn btn-danger" disabled={!info || info.canBeTerminated === '0' || !canOperate} title={lockOperate.title} onClick={() => info && setAsk(terminateAsk(info, () => navigate('/processes')))}>
              Terminate…
            </button>
          </div>
        }
      />
      {back}
      <ErrorBox text={error && `Could not reach the HCMP API: ${error}`} />
      {!info && !error && <Loading />}
      {info && (
        <dl style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '6px 16px', fontSize: 14, margin: '16px 0' }}>
          {(
            [
              ['Username', info.username],
              ['OS Username', info.osUsername],
              ['Namespace', info.namespace],
              ['Routine', info.routine],
              ['State', info.state],
              ['Client Name', info.clientName],
              ['Client IP', info.clientIP],
              ['EXE Name', info.exeName],
              ['Parent PID', info.parentPid],
              ['CPU Time', info.cpuTime],
              ['Elapsed', info.elapsedTime],
              ['Commands', info.commands],
              ['Globals', info.globals],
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
      )}
      {info && !canOperate && <p className="dim">Variables are only shown to users with HCMP_Operate.</p>}
      {info && canOperate && vars && (
        <>
          <h2 style={{ fontSize: 18 }}>Variables</h2>
          <DataTable columns={[{ key: 'name', label: 'Name', mono: true }, { key: 'value', label: 'Value', mono: true }]} rows={vars} rowKey={(r) => r.name} />
        </>
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}
