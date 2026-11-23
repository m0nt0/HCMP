import { useEffect, useState, type ReactNode } from 'react'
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
import { Local, msgTone, Pager, query, useApi, WithNs, type Paged } from './interopBits'
import { MessageModal } from './InteropMessages'

/// M18 phase 2: suspended messages, purge of management data, testing service. HCMP_Operate; opening or editing a message body needs HCMP_Messages.

const enc = encodeURIComponent
const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const
const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const
const pre = { margin: 0, padding: 12, background: 'var(--bg)', border: '1px solid var(--border)', borderRadius: 8, overflow: 'auto', maxHeight: 320, fontSize: 12.5, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' } as const

// ------------------------------------------------------------------ suspended messages

interface Msg {
  id: string
  sessionId: number | string
  status: string
  source: string
  target: string
  bodyClass: string
  timeCreated: string
  description: string
}
type Ask = { kind: 'resubmit' | 'discard'; m: Msg } | null

export function InteropSuspendedPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Suspended Messages"
        title="Suspended Messages"
        description="Messages whose processing was suspended after an error. Resubmit puts the message back on its target's queue, as it is or with an edited body; Discard gives up on it."
      />
      <WithNs>{(ns, picker) => <Suspended ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Suspended({ ns, picker }: { ns: string; picker: ReactNode }) {
  const nav = useNavigate()
  const lock = useLock('HCMP_Operate')
  const mayEdit = useCan('HCMP_Messages')
  const [target, setTarget] = useState('')
  const [applied, setApplied] = useState('')
  const [page, setPage] = useState(1)
  const list = useApi<Paged<Msg>>(ns ? `/interop/${enc(ns)}/suspended${query({ target: applied, page, pageSize: 50 })}` : null)
  const [ask, setAsk] = useState<Ask>(null)
  const [edit, setEdit] = useState<Msg | null>(null)
  const [open, setOpen] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const run = async () => {
    if (!ask) return
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/interop/${enc(ns)}/suspended/${enc(ask.m.id)}/${ask.kind}`, { method: 'POST', body: '{}' })
      notify(ask.kind === 'resubmit' ? `Message ${ask.m.id} was put back on the queue of ${ask.m.target}.` : `Message ${ask.m.id} was discarded.`, ask.kind === 'resubmit' ? 'Resubmitted' : 'Discarded')
      setAsk(null)
      list.reload()
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <>
      <form style={bar} onSubmit={(e) => { e.preventDefault(); setPage(1); setApplied(target) }}>
        {picker}
        <Field label="Target" id="sm-target">
          <input id="sm-target" className="input mono" style={{ width: 170 }} value={target} onChange={(e) => setTarget(e.target.value)} />
        </Field>
        <button className="btn btn-primary" type="submit">
          Filter
        </button>
        <button className="btn" type="button" onClick={list.reload}>
          Refresh
        </button>
      </form>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <>
          <Pager p={list.data} onPage={setPage} />
          {list.data.rows.length === 0 && <p className="dim">No suspended messages.</p>}
          {list.data.rows.length > 0 && (
            <DataTable
              columns={[
                { key: 'id', label: 'Id', mono: true, render: (m) => <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => setOpen(String(m.id))} aria-label={`Message ${m.id}`}>{m.id}</button>, text: (m) => String(m.id) },
                { key: 'timeCreated', label: 'Created', render: (m) => <Local value={m.timeCreated} />, text: (m) => m.timeCreated },
                { key: 'source', label: 'Source', mono: true },
                { key: 'target', label: 'Target', mono: true },
                { key: 'status', label: 'Status', render: (m) => <StatusPill tone={msgTone(m.status)}>{m.status}</StatusPill>, text: (m) => m.status },
                { key: 'bodyClass', label: 'Body class', mono: true },
                { key: 'description', label: 'Description' },
              ]}
              rows={list.data.rows}
              rowKey={(m) => String(m.id)}
              renderActions={(m) => (
                <RowMenu label={`Actions for message ${m.id}`}>
                  <button role="menuitem" onClick={() => { setError(null); setAsk({ kind: 'resubmit', m }) }} disabled={!!lock.disabled} title={lock.title}>
                    Resubmit…
                  </button>
                  <button role="menuitem" onClick={() => setEdit(m)} disabled={!!lock.disabled || !mayEdit} title={lock.title ?? (mayEdit ? undefined : 'Requires HCMP_Messages')}>
                    Edit and resubmit…
                  </button>
                  <button role="menuitem" className="menu-danger" onClick={() => { setError(null); setAsk({ kind: 'discard', m }) }} disabled={!!lock.disabled} title={lock.title}>
                    Discard…
                  </button>
                  <button role="menuitem" onClick={() => nav(`/interop/trace?session=${m.sessionId}`)}>
                    Visual trace
                  </button>
                </RowMenu>
              )}
            />
          )}
        </>
      )}
      {ask && (
        <ConfirmDialog
          title={`${ask.kind === 'resubmit' ? 'Resubmit' : 'Discard'} message ${ask.m.id}?`}
          consequence={
            ask.kind === 'resubmit' ? (
              <>Message <span className="mono">{ask.m.id}</span> goes back on the queue of <span className="mono">{ask.m.target}</span> and is processed again. If the cause of the failure is still there it will be suspended again.</>
            ) : (
              <>Message <span className="mono">{ask.m.id}</span> is marked Discarded and will not be processed. The message stays in the Message Viewer until it is purged.</>
            )
          }
          confirmLabel={ask.kind === 'resubmit' ? 'Resubmit message' : 'Discard message'}
          tone={ask.kind === 'resubmit' ? 'primary' : 'danger'}
          busy={busy}
          error={error}
          onConfirm={run}
          onClose={() => setAsk(null)}
        />
      )}
      {edit && <EditResubmit ns={ns} m={edit} onClose={() => setEdit(null)} onDone={() => { setEdit(null); list.reload() }} />}
      {open && <MessageModal ns={ns} id={open} onOpen={setOpen} onClose={() => setOpen(null)} onResent={() => list.reload()} />}
    </>
  )
}

function EditResubmit({ ns, m, onClose, onDone }: { ns: string; m: Msg; onClose: () => void; onDone: () => void }) {
  const body = useApi<{ kind: '' | 'xml' | 'json'; class: string; text: string }>(`/interop/${enc(ns)}/suspended/${enc(m.id)}/body`)
  const [text, setText] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const b = body.data
  const value = text ?? b?.text ?? ''
  const send = async (edited: boolean) => {
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/interop/${enc(ns)}/suspended/${enc(m.id)}/${edited ? 'edit-resubmit' : 'resubmit'}`, { method: 'POST', body: JSON.stringify({ text: value }) })
      notify(`Message ${m.id} was put back on the queue of ${m.target}${edited ? ' with the edited body' : ''}.`, 'Resubmitted')
      onDone()
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Modal title={`Edit and resubmit message ${m.id}`} onClose={onClose}>
      <div style={col}>
        <ErrorBox text={error ?? body.error} />
        {!b && !body.error && <Loading />}
        {b && b.kind === '' && (
          <p style={{ margin: 0, fontSize: 14 }}>
            The body class <span className="mono">{b.class}</span> cannot be edited as text (it is not XML or JSON enabled). It can only be resubmitted unchanged.
          </p>
        )}
        {b && b.kind !== '' && (
          <>
            <p className="dim" style={{ margin: 0, fontSize: 14 }}>
              Body of class <span className="mono">{b.class}</span> as {b.kind.toUpperCase()}. The edited text replaces the body of the message.
            </p>
            <textarea className="input mono" rows={14} value={value} onChange={(e) => setText(e.target.value)} spellCheck={false} aria-label={`Message body as ${b.kind}`} style={{ fontSize: 12.5, width: '100%', height: 'auto', minHeight: 260 }} />
          </>
        )}
        <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end', flexWrap: 'wrap' }}>
          <button className="btn" onClick={onClose}>
            Cancel
          </button>
          {b && b.kind === '' && (
            <button className="btn btn-primary" disabled={busy} onClick={() => send(false)}>
              Resubmit unchanged
            </button>
          )}
          {b && b.kind !== '' && (
            <button className="btn btn-primary" disabled={busy || value === b.text || !value.trim()} onClick={() => send(true)}>
              {busy ? 'Working…' : 'Resubmit with edited body'}
            </button>
          )}
        </div>
      </div>
    </Modal>
  )
}

// ------------------------------------------------------------------ purge

const TYPES: [string, string, string][] = [
  ['messages', 'Messages', 'Message headers (and their bodies when chosen below)'],
  ['log', 'Event log', 'Event log entries'],
  ['processes', 'Business process data', 'Business process instances whose messages are older than the limit'],
  ['alerts', 'Managed alerts', 'Managed alert records'],
]
interface PurgeResult {
  dryRun: boolean
  cutoff: string
  counts: Record<string, number>
}

export function InteropPurgePage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Purge Management Data"
        title="Purge Management Data"
        description="Delete old messages, event log entries, business process data and managed alerts. Count first, then purge; a purge cannot be undone."
      />
      <WithNs>{(ns, picker) => <Purge ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Purge({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Operate')
  const [types, setTypes] = useState<string[]>(['messages', 'log'])
  const [days, setDays] = useState('7')
  const [integrity, setIntegrity] = useState(true)
  const [bodies, setBodies] = useState(false)
  const [count, setCount] = useState<PurgeResult | null>(null)
  const [confirm, setConfirm] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  useEffect(() => setCount(null), [ns, types, days, integrity, bodies])
  const valid = types.length > 0 && /^\d+$/.test(days) && Number(days) <= 36500
  const body = (dryRun: boolean) => JSON.stringify({ types, keepDays: Number(days), keepIntegrity: integrity, bodiesToo: bodies, dryRun })
  const post = async (dryRun: boolean) => {
    setBusy(true)
    setError(null)
    try {
      const r = await apiFetch<PurgeResult>(`/interop/${enc(ns)}/purge`, { method: 'POST', body: body(dryRun) })
      if (dryRun) setCount(r)
      else {
        setConfirm(false)
        notify(`Purged: ${TYPES.filter(([k]) => k in r.counts).map(([k, l]) => `${l} ${r.counts[k]}`).join(', ')}.`, 'Purge done')
        setCount(null)
      }
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const total = count ? Object.values(count.counts).reduce((a, b) => a + b, 0) : 0
  return (
    <>
      <div style={bar}>{picker}</div>
      <ErrorBox text={confirm ? null : error} />
      <div className="card" style={{ padding: 18, ...col, maxWidth: 640 }}>
        <fieldset style={{ border: 0, padding: 0, margin: 0, ...col, gap: 8 }}>
          <legend style={{ fontSize: 14, fontWeight: 600, marginBottom: 6 }}>What to purge</legend>
          {TYPES.map(([k, label, help]) => (
            <label key={k} style={{ display: 'flex', gap: 10, alignItems: 'flex-start', fontSize: 14 }}>
              <input type="checkbox" checked={types.includes(k)} onChange={(e) => setTypes(e.target.checked ? [...types, k] : types.filter((x) => x !== k))} style={{ marginTop: 3 }} />
              <span>
                {label}
                <span className="dim" style={{ display: 'block', fontSize: 13 }}>{help}</span>
              </span>
            </label>
          ))}
        </fieldset>
        <Field label="Keep the last N days (0 = purge everything up to the end of today, UTC)" id="pg-days">
          <input id="pg-days" className="input mono" style={{ width: 120 }} type="number" min={0} max={36500} value={days} onChange={(e) => setDays(e.target.value)} />
        </Field>
        <label style={{ display: 'flex', gap: 10, fontSize: 14 }}>
          <input type="checkbox" checked={integrity} onChange={(e) => setIntegrity(e.target.checked)} />
          Keep integrity: only purge sessions whose messages are all finished
        </label>
        <label style={{ display: 'flex', gap: 10, fontSize: 14 }}>
          <input type="checkbox" checked={bodies} onChange={(e) => setBodies(e.target.checked)} />
          Also delete the message bodies
        </label>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <button className="btn btn-primary" disabled={!valid || busy} onClick={() => post(true)}>
            {busy && !confirm ? 'Counting…' : 'Count what would be purged'}
          </button>
        </div>
      </div>
      {count && (
        <section className="card" style={{ padding: 18, marginTop: 16, maxWidth: 640, ...col }} aria-label="Dry run result" role="status">
          <H2>Would be purged</H2>
          <p className="dim" style={{ margin: 0, fontSize: 13.5 }}>
            Everything older than <Local value={count.cutoff} />. Counts are by age; with "keep integrity" the real purge can delete fewer.
          </p>
          <dl style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '4px 20px', margin: 0 }}>
            {TYPES.filter(([k]) => k in count.counts).map(([k, label]) => (
              <div key={k} style={{ display: 'contents' }}>
                <dt className="dim">{label}</dt>
                <dd className="mono" style={{ margin: 0 }}>{count.counts[k].toLocaleString()}</dd>
              </div>
            ))}
          </dl>
          <div>
            <button className="btn btn-danger" disabled={total === 0 || !!lock.disabled} title={lock.title ?? (total === 0 ? 'Nothing to purge' : undefined)} onClick={() => { setError(null); setConfirm(true) }}>
              Purge…
            </button>
          </div>
        </section>
      )}
      {confirm && count && (
        <ConfirmDialog
          title="Purge management data?"
          consequence={
            <>
              Deletes up to{' '}
              {TYPES.filter(([k]) => k in count.counts)
                .map(([k, l]) => `${count.counts[k].toLocaleString()} ${l.toLowerCase()}`)
                .join(', ')}{' '}
              older than {days} day{days === '1' ? '' : 's'} in <span className="mono">{ns}</span>
              {bodies ? ', including message bodies' : ''}. This cannot be undone and takes a while on large tables.
            </>
          }
          confirmLabel="Purge now"
          busy={busy}
          error={error}
          onConfirm={() => post(false)}
          onClose={() => setConfirm(false)}
        />
      )}
    </>
  )
}

// ------------------------------------------------------------------ testing service

interface Targets {
  production: string
  running: boolean
  testingEnabled: boolean
  targets: { name: string; className: string; type: string; enabled: boolean; requests: string[] }[]
}
interface ClassInfo {
  class: string
  xml: boolean
  properties: { name: string; type: string; required: boolean }[]
}
interface TestResult {
  target: string
  requestClass: string
  sessionId: string | number
  error: string
  responseClass: string
  response: string
  responseKind: string
}

export function InteropTestingPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Testing Service"
        title="Testing Service"
        description="Send a test request to a business process or business operation of the running production and see its response or error. The request is a real message: it shows in the Message Viewer."
      />
      <WithNs>{(ns, picker) => <Testing ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Testing({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Operate')
  const t = useApi<Targets>(`/interop/${enc(ns)}/test/targets`)
  const [system, setSystem] = useState(false)
  const classes = useApi<string[]>(`/interop/${enc(ns)}/test/classes${system ? '?system=1' : ''}`)
  const [target, setTarget] = useState('')
  const [cls, setCls] = useState('')
  const [mode, setMode] = useState<'form' | 'xml'>('form')
  const [vals, setVals] = useState<Record<string, string>>({})
  const [xml, setXml] = useState('')
  const [result, setResult] = useState<TestResult | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const info = useApi<ClassInfo>(cls ? `/interop/${enc(ns)}/test/class?name=${enc(cls)}` : null)
  const tg = t.data?.targets.find((x) => x.name === target)
  const suggested = tg?.requests ?? []
  const known = !!info.data && info.data.class === cls
  useEffect(() => {
    setVals({})
    setResult(null)
  }, [cls, target])
  useEffect(() => { if (known && !info.data!.xml) setMode('form') }, [known, info.data])

  const send = async () => {
    setBusy(true)
    setError(null)
    setResult(null)
    try {
      const properties = Object.fromEntries(Object.entries(vals).filter(([, v]) => v !== ''))
      setResult(await apiFetch<TestResult>(`/interop/${enc(ns)}/test`, { method: 'POST', body: JSON.stringify({ target, requestClass: cls, ...(mode === 'xml' ? { xml } : { properties }) }) }))
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const ready = t.data?.running && t.data.testingEnabled

  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn" onClick={t.reload}>
          Refresh
        </button>
      </div>
      <ErrorBox text={t.error} />
      {!t.data && !t.error && <Loading />}
      {t.data && !t.data.running && <div className="callout" role="status">The production of this namespace is not running. Start it on the Productions page first.</div>}
      {t.data && t.data.running && !t.data.testingEnabled && <div className="callout" role="status">Testing is not enabled for {t.data.production}. Switch on "Testing enabled" in its production settings and update the production.</div>}
      {t.data && (
        <div className="card" style={{ padding: 18, ...col, maxWidth: 720, marginTop: 10 }}>
          <Field label="Target (business process or operation)" id="ts-target">
            <select id="ts-target" className="input mono" value={target} onChange={(e) => { setTarget(e.target.value); setCls('') }}>
              <option value="">Choose…</option>
              {t.data.targets.map((x) => (
                <option key={x.name} value={x.name}>
                  {x.name} ({x.type}{x.enabled ? '' : ', disabled'})
                </option>
              ))}
            </select>
          </Field>
          <Field label="Request class" id="ts-class">
            <input id="ts-class" className="input mono" list="ts-classes" value={cls} autoComplete="off" spellCheck={false} onChange={(e) => setCls(e.target.value)} placeholder={suggested[0] ?? 'Ens.Request subclass'} />
            <datalist id="ts-classes">
              {suggested.map((c) => <option key={'s' + c} value={c} />)}
              {classes.data?.filter((c) => !suggested.includes(c)).map((c) => <option key={c} value={c} />)}
            </datalist>
          </Field>
          <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 13.5 }}>
            <input type="checkbox" checked={system} onChange={(e) => setSystem(e.target.checked)} />
            Also list the product's own request classes
          </label>
          {suggested.length > 0 && !cls && <p className="dim" style={{ margin: 0, fontSize: 13.5 }}>{target} handles: {suggested.join(', ')}</p>}
          {cls && info.error && <ErrorBox text="This is not a request class of the namespace (Ens.Request subclass)." />}
          {known && info.data && (
            <>
              <div role="group" aria-label="Request input" style={{ display: 'flex', gap: 8 }}>
                <button className={mode === 'form' ? 'btn btn-primary' : 'btn'} aria-pressed={mode === 'form'} onClick={() => setMode('form')}>
                  Properties
                </button>
                <button className={mode === 'xml' ? 'btn btn-primary' : 'btn'} aria-pressed={mode === 'xml'} disabled={!info.data.xml} title={info.data.xml ? undefined : 'This class is not XML enabled'} onClick={() => setMode('xml')}>
                  Paste XML
                </button>
              </div>
              {mode === 'form' ? (
                info.data.properties.length === 0 ? (
                  <p className="dim" style={{ margin: 0 }}>This class has no simple properties; it is sent empty.</p>
                ) : (
                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(min(240px, 100%), 1fr))', gap: '14px 20px' }}>
                    {info.data.properties.map((p) => (
                      <Field key={p.name} label={`${p.name}${p.required ? ' *' : ''}`} id={`tp-${p.name}`}>
                        <input id={`tp-${p.name}`} className="input mono" value={vals[p.name] ?? ''} placeholder={p.type.split('.').pop()} onChange={(e) => setVals({ ...vals, [p.name]: e.target.value })} />
                      </Field>
                    ))}
                  </div>
                )
              ) : (
                <Field label="Request as XML" id="ts-xml">
                  <textarea id="ts-xml" className="input mono" rows={10} value={xml} onChange={(e) => setXml(e.target.value)} spellCheck={false} placeholder={`<${cls.split('.').pop()}>…</${cls.split('.').pop()}>`} style={{ fontSize: 12.5, height: 'auto', minHeight: 240 }} />
                </Field>
              )}
            </>
          )}
          <ErrorBox text={error} />
          <div>
            <button className="btn btn-primary" disabled={!ready || !target || !known || busy || (mode === 'xml' && !xml.trim())} onClick={send} {...lock}>
              {busy ? 'Sending…' : 'Send test request'}
            </button>
          </div>
        </div>
      )}
      {result && (
        <section className="card" style={{ padding: 18, marginTop: 16, maxWidth: 720, ...col }} aria-label="Test result" role="status">
          <H2>{result.error ? 'The target returned an error' : 'Request processed'}</H2>
          <p style={{ margin: 0, fontSize: 14 }}>
            Session <Link to={`/interop/trace?session=${result.sessionId}`} className="mono">{result.sessionId}</Link>: open its visual trace, or find the messages in the Message Viewer.
          </p>
          {result.error && <pre className="mono" style={{ ...pre, color: 'var(--danger)', borderColor: 'var(--danger)' }}>{result.error}</pre>}
          {!result.error && result.responseKind === 'none' && <p className="dim" style={{ margin: 0 }}>No response message (the target does not reply to this request).</p>}
          {result.response && (
            <>
              <p className="dim" style={{ margin: 0, fontSize: 13.5 }}>Response <span className="mono">{result.responseClass}</span></p>
              <pre className="mono" style={pre}>{result.response}</pre>
            </>
          )}
        </section>
      )}
    </>
  )
}
