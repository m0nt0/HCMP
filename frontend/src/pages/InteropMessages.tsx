import { useState, type ReactNode } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { DataTable } from '../components/DataTable'
import { Modal } from '../components/Modal'
import { notify } from '../components/Notice'
import { PageHeader, RowMenu, StatusPill } from '../components/ui'
import { useCan, useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, H2, Loading } from './pageBits'
import { errText } from './pageUtil'
import { Local, logTone, msgTone, Pager, query, toUtc, useApi, WithNs, type Paged } from './interopBits'
import { DicomView, Hl7View, type DicomDoc, type Hl7Doc } from './InteropEdi'

interface Msg {
  id: string
  sessionId: number | string
  type: string
  status: string
  source: string
  target: string
  bodyClass: string
  timeCreated: string
  timeProcessed: string
  priority: string
  description: string
  correspondingId: string
  processId: string | number
  resent: boolean
}
interface Detail {
  header: Msg
  body: { class: string; kind: 'none' | 'missing' | 'text' | 'xml' | 'properties' | 'stream'; text: string; xml: string; properties: { name: string; type: string; value: string }[]; truncated: boolean; error?: string; hl7?: Hl7Doc; dicom?: DicomDoc }
  trace: Msg[]
}

const STATUSES = ['Created', 'Queued', 'Delivered', 'Discarded', 'Suspended', 'Deferred', 'Completed', 'Aborted', 'Error']

const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const

/// Interoperability → Message Viewer: search Ens.MessageHeader (server-side paging), detail with body and the session trace as an ordered
/// list (the visual trace is phase 2), resend.
export function InteropMessagesPage() {
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Message Viewer" title="Message Viewer" description="Messages of an interoperability namespace, newest first. Times are your local time." />
      <WithNs>{(ns, picker) => <Messages ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Messages({ ns, picker }: { ns: string; picker: ReactNode }) {
  const nav = useNavigate()
  const empty = { from: '', to: '', source: '', target: '', status: '', session: '' }
  const [f, setF] = useState(empty) // the form
  const [applied, setApplied] = useState(empty) // what the list shows
  const [page, setPage] = useState(1)
  const [open, setOpen] = useState<string | null>(null)
  const path = `/interop/${encodeURIComponent(ns)}/messages${query({ ...applied, from: toUtc(applied.from), to: toUtc(applied.to), page, pageSize: 50 })}`
  const list = useApi<Paged<Msg>>(ns ? path : null)
  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF({ ...f, [k]: e.target.value })
  const search = () => {
    setPage(1)
    setApplied(f)
  }

  return (
    <>
      <form
        style={bar}
        onSubmit={(e) => {
          e.preventDefault()
          search()
        }}
      >
        {picker}
        <Field label="From" id="mv-from">
          <input id="mv-from" className="input" type="datetime-local" value={f.from} onChange={set('from')} />
        </Field>
        <Field label="To" id="mv-to">
          <input id="mv-to" className="input" type="datetime-local" value={f.to} onChange={set('to')} />
        </Field>
        <Field label="Source" id="mv-src">
          <input id="mv-src" className="input mono" style={{ width: 150 }} value={f.source} onChange={set('source')} />
        </Field>
        <Field label="Target" id="mv-tgt">
          <input id="mv-tgt" className="input mono" style={{ width: 150 }} value={f.target} onChange={set('target')} />
        </Field>
        <Field label="Status" id="mv-status">
          <select id="mv-status" className="input" value={f.status} onChange={set('status')}>
            <option value="">Any</option>
            {STATUSES.map((s) => (
              <option key={s}>{s}</option>
            ))}
          </select>
        </Field>
        <Field label="Session" id="mv-session">
          <input id="mv-session" className="input mono" style={{ width: 100 }} inputMode="numeric" value={f.session} onChange={set('session')} />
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
              {
                key: 'id',
                label: 'Id',
                mono: true,
                render: (m) => (
                  <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => setOpen(m.id)} aria-label={`Message ${m.id}`}>
                    {m.id}
                  </button>
                ),
                text: (m) => m.id,
              },
              { key: 'timeCreated', label: 'Created', render: (m) => <Local value={m.timeCreated} />, text: (m) => m.timeCreated },
              { key: 'source', label: 'Source', mono: true },
              { key: 'target', label: 'Target', mono: true },
              { key: 'status', label: 'Status', render: (m) => <StatusPill tone={msgTone(m.status)}>{m.status}</StatusPill>, text: (m) => m.status },
              { key: 'type', label: 'Type' },
              { key: 'bodyClass', label: 'Body class', mono: true },
              { key: 'sessionId', label: 'Session', mono: true },
            ]}
            rows={list.data.rows}
            rowKey={(m) => m.id}
            renderActions={(m) => (
              <RowMenu label={`Actions for message ${m.id}`}>
                <button role="menuitem" onClick={() => setOpen(m.id)}>
                  Details and trace
                </button>
                <button role="menuitem" onClick={() => nav(`/interop/trace?session=${m.sessionId}`)}>
                  Visual trace
                </button>
              </RowMenu>
            )}
          />
        </>
      )}
      {open && <MessageModal ns={ns} id={open} onOpen={setOpen} onClose={() => setOpen(null)} onResent={() => list.reload()} />}
    </>
  )
}

export function MessageModal({ ns, id, onOpen, onClose, onResent }: { ns: string; id: string; onOpen: (id: string) => void; onClose: () => void; onResent: () => void }) {
  const lock = useLock('HCMP_Operate')
  // message contents can hold patient data: only HCMP_Messages may open them (doc/authorization.md)
  const mayRead = useCan('HCMP_Messages')
  const d = useApi<Detail>(mayRead ? `/interop/${encodeURIComponent(ns)}/messages/${encodeURIComponent(id)}` : null)
  const [confirm, setConfirm] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const h = d.data?.header
  const b = d.data?.body

  const resend = async () => {
    setBusy(true)
    setError(null)
    try {
      const r = await apiFetch<{ newId: string }>(`/interop/${encodeURIComponent(ns)}/messages/${encodeURIComponent(id)}/resend`, { method: 'POST', body: '{}' })
      setConfirm(false)
      notify(`Message ${id} was resent as new message ${r.newId}.`, 'Resend')
      onResent()
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <Modal title={`Message ${id}`} onClose={onClose} wide>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        {!mayRead && (
          <p role="note" style={{ margin: 0, fontSize: 14 }}>
            Message contents can hold patient data. Opening them needs the <b className="mono">HCMP_Messages</b> permission
            (part of the HCMP_Operator and HCMP_Administrator roles).
          </p>
        )}
        <ErrorBox text={d.error} />
        {mayRead && !d.data && !d.error && <Loading />}
        {h && b && (
          <>
            <dl style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '6px 16px', fontSize: 14, margin: 0 }}>
              {(
                [
                  ['Status', h.status],
                  ['Type', h.type],
                  ['Source', h.source],
                  ['Target', h.target],
                  ['Session', String(h.sessionId)],
                  ['Created (UTC)', h.timeCreated],
                  ['Processed (UTC)', h.timeProcessed],
                  ['Priority', h.priority],
                  ['Body class', h.bodyClass],
                  ['Description', h.description],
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
            <H2>Body</H2>
            {b.kind === 'missing' && <p className="dim">The body is no longer available (purged, or its class is not in this namespace).</p>}
            {b.kind === 'none' && <p className="dim">No body.</p>}
            {b.error && <ErrorBox text={b.error} />}
            {b.kind === 'text' && <pre className="mono" style={pre}>{b.text}</pre>}
            {b.kind === 'xml' && <pre className="mono" style={pre}>{b.xml}</pre>}
            {b.kind === 'properties' && (
              <>
                <dl style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '4px 16px', fontSize: 13.5, margin: 0 }}>
                  {b.properties.map((p) => (
                    <div key={p.name} style={{ display: 'contents' }}>
                      <dt className="dim mono">{p.name}</dt>
                      <dd className="mono" style={{ margin: 0, minWidth: 0, overflowWrap: 'anywhere' }}>{p.value || '—'}</dd>
                    </div>
                  ))}
                </dl>
                {b.xml && <pre className="mono" style={pre}>{b.xml}</pre>}
              </>
            )}
            {b.hl7 && (
              <>
                <H2>HL7 segments</H2>
                <Hl7View doc={b.hl7} />
              </>
            )}
            {b.dicom && (
              <>
                <H2>DICOM document</H2>
                <DicomView doc={b.dicom} />
              </>
            )}
            {!!b.truncated && <p className="dim">Truncated to the first 64 KB.</p>}
            <div style={{ display: 'flex', gap: 10, alignItems: 'center', flexWrap: 'wrap' }}>
              <H2>Session trace ({d.data!.trace.length})</H2>
              <Link className="btn" to={`/interop/trace?session=${h.sessionId}`}>
                Visual trace
              </Link>
            </div>
            <ol style={{ margin: 0, paddingLeft: 22, display: 'flex', flexDirection: 'column', gap: 6 }}>
              {d.data!.trace.map((m) => (
                <li key={m.id} style={{ fontWeight: m.id === id ? 600 : 400 }}>
                  <button className="btn btn-ghost mono" style={{ padding: '0 6px', minHeight: 28, height: 28 }} onClick={() => onOpen(m.id)} aria-current={m.id === id}>
                    #{m.id}
                  </button>{' '}
                  <span className="mono">
                    {m.source} → {m.target}
                  </span>{' '}
                  <StatusPill tone={msgTone(m.status)}>{m.status}</StatusPill>{' '}
                  <span className="dim">{m.type}</span>
                </li>
              ))}
            </ol>
            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <button className="btn" onClick={() => { setError(null); setConfirm(true) }} {...lock}>
                Resend…
              </button>
            </div>
          </>
        )}
      </div>
      {confirm && (
        <ConfirmDialog
          title={`Resend message ${id}?`}
          consequence={
            <>
              A copy of message <span className="mono">{id}</span> is created and queued again for <span className="mono">{h?.target}</span>. The target will process it
              a second time; the original stays unchanged.
            </>
          }
          confirmLabel="Resend message"
          tone="primary"
          busy={busy}
          error={error}
          onConfirm={resend}
          onClose={() => setConfirm(false)}
        />
      )}
    </Modal>
  )
}

const pre = { margin: 0, padding: 12, background: 'var(--bg)', border: '1px solid var(--border)', borderRadius: 8, overflow: 'auto', maxHeight: 280, fontSize: 12.5, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' } as const

interface LogRow {
  id: string
  type: string
  time: string
  source: string
  job: string
  sessionId: string | number
  text: string
  sourceClass: string
}

const LOG_TYPES = ['Error', 'Warning', 'Info', 'Alert', 'Trace']

/// Interoperability → Event Log (Ens_Util.Log): type chips, source, session, text, paging.
export function InteropLogPage() {
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Event Log" title="Event Log" description="Errors, warnings and information logged by the productions of a namespace, newest first." />
      <WithNs>{(ns, picker) => <Log ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Log({ ns, picker }: { ns: string; picker: ReactNode }) {
  const [types, setTypes] = useState<string[]>(['Error', 'Warning', 'Alert'])
  const [f, setF] = useState({ source: '', session: '', text: '' })
  const [applied, setApplied] = useState(f)
  const [page, setPage] = useState(1)
  const path = `/interop/${encodeURIComponent(ns)}/log${query({ ...applied, type: types.join(','), page, pageSize: 50 })}`
  const list = useApi<Paged<LogRow>>(ns && types.length ? path : null)
  const toggle = (t: string) => {
    setTypes(types.includes(t) ? types.filter((x) => x !== t) : [...types, t])
    setPage(1)
  }
  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF({ ...f, [k]: e.target.value })
  return (
    <>
      <form
        style={bar}
        onSubmit={(e) => {
          e.preventDefault()
          setPage(1)
          setApplied(f)
        }}
      >
        {picker}
        <Field label="Source" id="el-src">
          <input id="el-src" className="input mono" style={{ width: 150 }} value={f.source} onChange={set('source')} />
        </Field>
        <Field label="Session" id="el-session">
          <input id="el-session" className="input mono" style={{ width: 100 }} inputMode="numeric" value={f.session} onChange={set('session')} />
        </Field>
        <Field label="Text contains" id="el-text" grow>
          <input id="el-text" className="input" value={f.text} onChange={set('text')} />
        </Field>
        <button className="btn btn-primary" type="submit">
          Search
        </button>
      </form>
      <div role="group" aria-label="Event types" style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 10 }}>
        {LOG_TYPES.map((t) => (
          <button key={t} className={types.includes(t) ? 'btn btn-primary' : 'btn'} aria-pressed={types.includes(t)} onClick={() => toggle(t)}>
            {t}
          </button>
        ))}
      </div>
      <ErrorBox text={list.error} />
      {types.length === 0 && <p className="dim">Select at least one event type.</p>}
      {!list.data && !list.error && types.length > 0 && <Loading />}
      {list.data && types.length > 0 && (
        <>
          <Pager p={list.data} onPage={setPage} />
          <DataTable
            columns={[
              { key: 'time', label: 'Time', render: (r) => <Local value={r.time} />, text: (r) => r.time },
              { key: 'type', label: 'Type', render: (r) => <StatusPill tone={logTone(r.type)}>{r.type}</StatusPill>, text: (r) => r.type },
              { key: 'source', label: 'Source', mono: true },
              { key: 'text', label: 'Text', render: (r) => <span style={{ overflowWrap: 'anywhere' }}>{r.text}</span>, text: (r) => r.text },
              { key: 'sessionId', label: 'Session', mono: true },
              { key: 'job', label: 'Job', mono: true },
            ]}
            rows={list.data.rows}
            rowKey={(r) => r.id}
          />
        </>
      )}
    </>
  )
}
