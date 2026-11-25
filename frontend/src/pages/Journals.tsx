import { useEffect, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { DataTable } from '../components/DataTable'
import { notify } from '../components/Notice'
import { PageHeader, RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { Confirm, ErrorBox, Loading, type Ask } from './pageBits'

interface JournalFile {
  name: string
  size: string
  created: string
  reason: string
  dataSize: string
  current: number
}

interface JournalRecord {
  address: string
  type: string
  time: string
  process: number
  inTransaction: number
  reference?: string
  newValue?: string
  oldValue?: string
}

const mb = (bytes: string) => `${(Number(bytes) / 1048576).toFixed(1)} MB`

/// Monitoring → Journals. Files, records of one file, and the two purges the stock portal offers. Both purges
/// go through %SYS.Journal.File and always keep the files needed for transaction rollback / crash recovery.
export function JournalsPage() {
  const lockOperate = useLock('HCMP_Operate')
  const navigate = useNavigate()
  const [rows, setRows] = useState<JournalFile[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)

  const load = () => {
    apiFetch<JournalFile[]>('/journals')
      .then((r) => {
        setRows(r)
        setError(null)
      })
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])

  const purge = () =>
    setAsk({
      title: 'Purge journal files?',
      body: <>Deletes the journal files that are older than the configured purge policy (days and backups to keep), except files still needed for transaction rollback or crash recovery. This cannot be undone.</>,
      label: 'Purge',
      run: async () => {
        const r = await apiFetch<{ days: number; backups: number }>('/journals/purge', { method: 'POST', body: '{}' })
        notify(`Purged per policy (${r.days} days, ${r.backups} backups).`)
        load()
      },
    })
  const purgeAll = () =>
    setAsk({
      title: 'Purge all journal files not needed for transactions?',
      body: <>Deletes every journal file that is not required for transaction rollback or crash recovery, regardless of the purge policy. Post-backup journal files are not necessarily preserved. This cannot be undone.</>,
      label: 'Purge all',
      run: async () => {
        await apiFetch('/journals/purge-all', { method: 'POST', body: '{}' })
        notify('Purged all journal files not needed for transactions.')
        load()
      },
    })

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Journals"
        title="Journals"
        description={rows ? `${rows.length} journal files. Open a file's records from its row menu.` : 'Journal files of this instance.'}
        actions={
          <>
            <button className="btn" onClick={load}>
              Refresh
            </button>
            <button className="btn btn-danger" onClick={purge} {...lockOperate}>
              Purge…
            </button>
            <button className="btn btn-danger" onClick={purgeAll} {...lockOperate}>
              Purge all not needed…
            </button>
          </>
        }
      />
      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            { key: 'name', label: 'File', mono: true },
            { key: 'size', label: 'Size', render: (r) => mb(r.size) },
            { key: 'created', label: 'Created', mono: true },
            { key: 'reason', label: 'Reason' },
            { key: 'current', label: 'Status', render: (r) => (r.current ? <StatusPill tone="success">Current</StatusPill> : null) },
          ]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <RowMenu label={`Actions for ${row.name}`}>
              <button role="menuitem" onClick={() => navigate(`/journals/records?file=${encodeURIComponent(row.name)}`)} {...lockOperate}>
                View records
              </button>
            </RowMenu>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}

/// One journal file, 100 records per page. The server gives the address the next page starts at; Prev walks
/// back through the addresses already visited (the journal has no cheap record count).
export function JournalRecordsPage() {
  const [params] = useSearchParams()
  const file = params.get('file') ?? ''
  const [trail, setTrail] = useState<string[]>([''])
  const [page, setPage] = useState<{ rows: JournalRecord[]; next: string } | null>(null)
  const [error, setError] = useState<string | null>(null)
  const from = trail[trail.length - 1]

  useEffect(() => {
    setPage(null)
    apiFetch<{ rows: JournalRecord[]; next: string }>(`/journals/records?file=${encodeURIComponent(file)}&from=${encodeURIComponent(from)}`)
      .then((r) => {
        setPage(r)
        setError(null)
      })
      .catch((err: Error) => setError(err.message))
  }, [file, from])

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Journals"
        title="Journal records"
        description={
          <>
            <Link to="/journals">← Journals</Link> · <span className="mono">{file}</span>
          </>
        }
        actions={
          <>
            <button className="btn" disabled={trail.length < 2} onClick={() => setTrail(trail.slice(0, -1))}>
              Previous
            </button>
            <button className="btn" disabled={!page?.next} onClick={() => page && setTrail([...trail, page.next])}>
              Next
            </button>
          </>
        }
      />
      <ErrorBox text={error} />
      {!page && !error && <Loading />}
      {page && (
        <DataTable
          columns={[
            { key: 'address', label: 'Address', mono: true },
            { key: 'type', label: 'Type', mono: true },
            { key: 'time', label: 'Time', mono: true },
            { key: 'process', label: 'Process', mono: true },
            { key: 'inTransaction', label: 'Tx', render: (r) => (r.inTransaction ? 'yes' : '') },
            { key: 'reference', label: 'Global', mono: true },
            { key: 'newValue', label: 'New value', mono: true },
            { key: 'oldValue', label: 'Old value', mono: true },
          ]}
          rows={page.rows}
          rowKey={(r) => r.address}
        />
      )}
    </>
  )
}
