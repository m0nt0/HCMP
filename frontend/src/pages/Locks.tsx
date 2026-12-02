import { useEffect, useRef, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { useAutoRefresh } from '../lib/useAutoRefresh'
import { Confirm, ErrorBox, Loading, type Ask } from './pageBits'

interface LockRow {
  delKey: string
  resource: string
  owner: string
  mode: string
  counts: string
  namespace: string
}

/// System Operations → Locks. Live lock table; Remove releases one stuck lock (needs HCMP_Operate).
export function LocksPage() {
  const lockOperate = useLock('HCMP_Operate')
  const [rows, setRows] = useState<LockRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
  const askOpen = useRef(false)
  askOpen.current = !!ask

  const load = () => {
    apiFetch<LockRow[]>('/locks')
      .then((r) => {
        setRows(r)
        setError(null)
      })
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])
  useAutoRefresh(load, () => askOpen.current, 10000)

  const remove = (row: LockRow) =>
    setAsk({
      title: 'Remove lock?',
      body: (
        <>
          Remove lock <span className="mono">{row.resource}</span> held by <span className="mono">{row.owner}</span>? The process still believes it holds the lock,
          so this can corrupt whatever it is protecting. This cannot be undone.
        </>
      ),
      label: 'Remove lock',
      run: async () => {
        await apiFetch('/locks/remove', { method: 'POST', body: JSON.stringify({ delKey: row.delKey }) })
        load()
      },
    })

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Locks"
        title="Locks"
        description="Locks currently held on this instance (transient runtime state), refreshed every 10 seconds. A stuck lock can be removed from its row."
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
            { key: 'resource', label: 'Resource', mono: true },
            { key: 'owner', label: 'Owner (PID)', mono: true },
            { key: 'mode', label: 'Mode', mono: true },
            { key: 'counts', label: 'Count', mono: true },
            { key: 'namespace', label: 'Namespace', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => r.delKey}
          renderActions={(row) => (
            <button className="btn btn-danger" onClick={() => remove(row)} {...lockOperate}>
              Remove…
            </button>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}
