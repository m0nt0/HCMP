import { useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader } from '../components/ui'
import { ErrorBox, Field, Loading } from './pageBits'
import { Local, Pager, query, toUtc, useApi, type Paged } from './interopBits'

/// HCMP's own audit log (%ZHCMP.Data.AuditLog: every settings, sync, install and Interoperability change HCMP made). Needs HCMP_Security.

interface Row {
  id: string
  when: string
  actor: string
  category: string
  message: string
  target: string
}

const empty = { category: '', user: '', target: '', text: '', from: '', to: '' }

export function AuditLogPage() {
  const [f, setF] = useState(empty) // the form
  const [applied, setApplied] = useState(empty) // what the list shows
  const [page, setPage] = useState(1)
  const path = `/audit-log${query({ ...applied, from: toUtc(applied.from), to: toUtc(applied.to), page, pageSize: 50 })}`
  const list = useApi<Paged<Row> & { categories: string[] }>(path)
  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF({ ...f, [k]: e.target.value })
  return (
    <>
      <PageHeader
        breadcrumb="HCMP / Audit Log"
        title="Audit Log"
        description="Changes made through HCMP, newest first: settings, config sync, installs and every Interoperability write. Request bodies and passwords are never logged. Times are your local time."
      />
      <form
        style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 }}
        onSubmit={(e) => {
          e.preventDefault()
          setPage(1)
          setApplied(f)
        }}
      >
        <Field label="Category" id="al-cat">
          <select id="al-cat" className="input" value={f.category} onChange={set('category')}>
            <option value="">All</option>
            {(list.data?.categories ?? []).map((c) => (
              <option key={c} value={c}>
                {c.toLowerCase()}
              </option>
            ))}
          </select>
        </Field>
        <Field label="User" id="al-user">
          <input id="al-user" className="input mono" style={{ width: 140 }} value={f.user} onChange={set('user')} />
        </Field>
        <Field label="Target" id="al-target">
          <input id="al-target" className="input mono" style={{ width: 140 }} value={f.target} onChange={set('target')} />
        </Field>
        <Field label="Text contains" id="al-text" grow>
          <input id="al-text" className="input" value={f.text} onChange={set('text')} />
        </Field>
        <Field label="From" id="al-from">
          <input id="al-from" className="input" type="datetime-local" value={f.from} onChange={set('from')} />
        </Field>
        <Field label="To" id="al-to">
          <input id="al-to" className="input" type="datetime-local" value={f.to} onChange={set('to')} />
        </Field>
        <button className="btn btn-primary" type="submit">
          Search
        </button>
        <button className="btn" type="button" onClick={() => { setF(empty); setApplied(empty); setPage(1) }}>
          Clear
        </button>
      </form>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <>
          <Pager p={list.data} onPage={setPage} />
          <DataTable
            columns={[
              { key: 'when', label: 'Time', render: (r: Row) => <Local value={r.when} />, text: (r) => r.when },
              { key: 'category', label: 'Category', mono: true },
              { key: 'actor', label: 'User', mono: true },
              { key: 'target', label: 'Target', mono: true },
              { key: 'message', label: 'Message', render: (r: Row) => <span style={{ overflowWrap: 'anywhere' }}>{r.message}</span>, text: (r) => r.message },
            ]}
            rows={list.data.rows}
            rowKey={(r) => r.id}
          />
        </>
      )}
    </>
  )
}
