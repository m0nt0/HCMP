import { useMemo, useState, type FormEvent } from 'react'
import { Field as TypedField, humanize, type FieldMeta, type RefSpec } from '../components/ConfigForm'
import { Modal } from '../components/Modal'
import { notify } from '../components/Notice'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, H2, Loading } from './pageBits'
import { errText } from './pageUtil'
import { useApi } from './interopBits'

/// M18 phase 2: editors of the production configuration (item, production settings, add, clone). The server (%ZHCMP.Portal.Interop.Config)
/// owns the rules; the forms follow its setting metadata (type, min/max, value list, description) with the same typed controls as the config forms.

export interface SettingMeta {
  target: string
  name: string
  label: string
  category: string
  description: string
  type: string
  default: string | number
  min: string | number
  max: string | number
  maxLen: string | number
  valueList: string
  displayList: string
  overridden: boolean | number
  value: string | number
}
export interface ItemDetail {
  name: string
  className: string
  adapterClass: string
  type: string
  description: string
  enabled: boolean
  poolSize: number
  comment: string
  category: string
  schedule: string
  logTraceEvents: boolean
  foreground: boolean
  settings: SettingMeta[]
}
interface ProdSettings {
  name: string
  description: string
  actorPoolSize: number
  testingEnabled: boolean
  logGeneralTraceEvents: boolean
  settings: SettingMeta[]
}

/// Item settings that name another object of the same namespace/production: a search over that kind only.
const SETTING_REFS: Record<string, Omit<RefSpec, 'scope'>> = {
  Credentials: { kind: 'credential' },
  TargetConfigNames: { kind: 'item', multi: true },
  TargetConfigName: { kind: 'item' },
}

const key = (s: SettingMeta) => `${s.target}.${s.name}`
const num = (v: string | number) => (v === '' || v == null ? undefined : Number(v))

/// Server setting metadata -> the field kind the shared typed control understands.
function fieldMeta(s: SettingMeta): { kind: 'boolean' | 'integer' | 'enum' | 'string'; meta: FieldMeta } {
  const help = s.description + (s.overridden ? '' : s.default !== '' ? ` Default: ${s.default}.` : '')
  if (s.type.includes('Boolean')) return { kind: 'boolean', meta: { type: 'boolean', help } }
  if (s.valueList) {
    const sep = s.valueList[0]
    const values = s.valueList.split(sep).slice(1)
    const labels = s.displayList ? s.displayList.split(s.displayList[0]).slice(1) : values
    return { kind: 'enum', meta: { type: 'enum', values, labels, help } }
  }
  const whole = s.type.includes('Integer') || (s.type.includes('Numeric') && !String(s.default).includes('.') && !String(s.value).includes('.'))
  if (whole && (s.type.includes('Integer') || s.type.includes('Numeric'))) return { kind: 'integer', meta: { type: 'integer', min: num(s.min), max: num(s.max), help } }
  return { kind: 'string', meta: { type: 'string', help: s.maxLen ? `${help} (up to ${s.maxLen} characters)` : help } }
}

/// The settings of one host/adapter/production grouped by category. draft/setDraft are keyed by "Target.Name".
function SettingsForm({ settings, draft, setDraft, idPrefix, disabled, scope }: { settings: SettingMeta[]; draft: Record<string, unknown>; setDraft: (d: Record<string, unknown>) => void; idPrefix: string; disabled?: boolean; scope?: string[] }) {
  const groups = useMemo(() => {
    const g = new Map<string, SettingMeta[]>()
    for (const s of settings) g.set(`${s.target === 'Adapter' ? 'Adapter: ' : ''}${s.category}`, [...(g.get(`${s.target === 'Adapter' ? 'Adapter: ' : ''}${s.category}`) ?? []), s])
    return [...g.entries()]
  }, [settings])
  const [open, setOpen] = useState<Record<string, boolean>>({})
  return (
    <>
      {groups.map(([title, list]) => {
        // groups holding an overridden setting start open, the rest are collapsed (hosts have ~20 settings)
        const isOpen = open[title] ?? list.some((s) => s.overridden || String(draft[key(s)] ?? '') !== String(s.value ?? ''))
        return (
          <section key={title} className="card" style={{ padding: 0 }}>
            <button type="button" className="btn btn-ghost" aria-expanded={isOpen} onClick={() => setOpen({ ...open, [title]: !isOpen })} style={{ width: '100%', justifyContent: 'space-between', padding: '10px 16px', height: 'auto', minHeight: 44 }}>
              <span style={{ fontWeight: 600 }}>{title}</span>
              <span className="dim" style={{ fontSize: 13 }}>
                {list.length} setting{list.length === 1 ? '' : 's'} {isOpen ? '▾' : '▸'}
              </span>
            </button>
            {isOpen && (
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(min(300px, 100%), 1fr))', gap: '18px 24px', padding: '4px 16px 16px' }}>
                {list.map((s) => {
                  const { kind, meta } = fieldMeta(s)
                  const v = draft[key(s)]
                  return (
                    <div key={key(s)} style={{ minWidth: 0 }}>
                      <TypedField id={`${idPrefix}-${key(s)}`} name={s.name} meta={meta} kind={kind} label={s.label || humanize(s.name)} value={v} changed={String(v ?? '') !== String(s.value ?? '')} disabled={disabled} onChange={(nv) => setDraft({ ...draft, [key(s)]: nv })} refSpec={scope && s.target !== 'Adapter' && SETTING_REFS[s.name] ? { ...SETTING_REFS[s.name], scope } : undefined} />
                      {!!s.overridden && String(v ?? '') !== String(s.default ?? '') && (
                        <button type="button" className="btn btn-ghost" disabled={disabled} style={{ minHeight: 28, height: 28, padding: '0 6px', fontSize: 13 }} onClick={() => setDraft({ ...draft, [key(s)]: s.default })}>
                          Use default ({String(s.default) || 'empty'})
                        </button>
                      )}
                    </div>
                  )
                })}
              </div>
            )}
          </section>
        )
      })}
    </>
  )
}

/// Changed settings for the wire: a value equal to the default of an overridden setting drops the override ("").
function changedSettings(settings: SettingMeta[], draft: Record<string, unknown>) {
  const out: { target: string; name: string; value: string }[] = []
  for (const s of settings) {
    const v = String(draft[key(s)] ?? '')
    if (v === String(s.value ?? '')) continue
    out.push({ target: s.target, name: s.name, value: s.overridden && v === String(s.default ?? '') ? '' : v })
  }
  return out
}

const initial = (settings: SettingMeta[]) => Object.fromEntries(settings.map((s) => [key(s), s.value]))
const box = { display: 'flex', flexDirection: 'column', gap: 14 } as const
const row = { display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(min(240px, 100%), 1fr))', gap: '16px 24px' } as const

/// Editor of one item: core fields + settings. Saves the changed fields only.
export function ItemEditor({ ns, prod, item, onDone }: { ns: string; prod: string; item: string; onDone: (saved: boolean) => void }) {
  const lock = useLock('HCMP_Config')
  const base = `/interop/${encodeURIComponent(ns)}/config/${encodeURIComponent(prod)}/items/${encodeURIComponent(item)}`
  const d = useApi<ItemDetail>(base)
  if (d.error) return <ErrorBox text={d.error} />
  if (!d.data) return <Loading />
  return <ItemForm key={d.data.name} d={d.data} base={base} scope={[ns, prod]} lock={lock} onDone={onDone} />
}

function ItemForm({ d, base, scope, lock, onDone }: { d: ItemDetail; base: string; scope: string[]; lock: { disabled?: true; title?: string }; onDone: (saved: boolean) => void }) {
  const [core, setCore] = useState({ enabled: d.enabled ? 1 : 0, poolSize: String(d.poolSize), comment: d.comment, category: d.category, schedule: d.schedule, logTraceEvents: d.logTraceEvents ? 1 : 0 })
  const [draft, setDraft] = useState<Record<string, unknown>>(() => initial(d.settings))
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const set = (k: keyof typeof core) => (v: unknown) => setCore({ ...core, [k]: v as never })
  const changes = changedSettings(d.settings, draft)
  const dirty =
    changes.length > 0 ||
    core.enabled !== (d.enabled ? 1 : 0) || core.poolSize !== String(d.poolSize) || core.comment !== d.comment || core.category !== d.category || core.schedule !== d.schedule || core.logTraceEvents !== (d.logTraceEvents ? 1 : 0)
  const poolBad = !/^\d+$/.test(core.poolSize)

  const save = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await apiFetch(base, { method: 'PUT', body: JSON.stringify({ ...core, poolSize: Number(core.poolSize), settings: changes }) })
      notify(`${d.name} saved. A running production applies it with "Update production".`, 'Item saved')
      onDone(true)
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <form onSubmit={save} style={box} aria-label={`Edit ${d.name}`}>
      <H2>
        Edit <span className="mono">{d.name}</span>
      </H2>
      <p className="dim" style={{ margin: 0, fontSize: 14 }}>
        <span className="mono">{d.className}</span>
        {d.adapterClass ? (
          <>
            {' '}
            with adapter <span className="mono">{d.adapterClass}</span>
          </>
        ) : null}
        . {d.description}
      </p>
      <ErrorBox text={error} />
      <div className="card" style={{ padding: 16, ...row }}>
        <TypedField id="ie-enabled" name="Enabled" kind="boolean" label="Enabled" value={core.enabled} changed={core.enabled !== (d.enabled ? 1 : 0)} disabled={!!lock.disabled} onChange={set('enabled')} meta={{ type: 'boolean', help: 'A disabled item is part of the production but has no jobs.' }} />
        <TypedField id="ie-pool" name="PoolSize" kind="integer" label="Pool size" value={core.poolSize} changed={core.poolSize !== String(d.poolSize)} disabled={!!lock.disabled} onChange={set('poolSize')} meta={{ type: 'integer', min: 0, help: 'Number of jobs started for this item.' }} />
        <TypedField id="ie-log" name="LogTraceEvents" kind="boolean" label="Log trace events" value={core.logTraceEvents} changed={core.logTraceEvents !== (d.logTraceEvents ? 1 : 0)} disabled={!!lock.disabled} onChange={set('logTraceEvents')} meta={{ type: 'boolean', help: 'Write trace events of this item to the event log (development).' }} />
        <TypedField id="ie-cat" name="Category" kind="string" label="Category" value={core.category} changed={core.category !== d.category} disabled={!!lock.disabled} onChange={set('category')} meta={{ type: 'string', help: 'Comma-separated list; only used to group items on screen.' }} />
        <TypedField id="ie-sched" name="Schedule" kind="string" label="Schedule" value={core.schedule} changed={core.schedule !== d.schedule} disabled={!!lock.disabled} onChange={set('schedule')} meta={{ type: 'string', help: 'Times to stop and restart the item, or @name of a schedule specification.' }} />
        <TypedField id="ie-comment" name="Comment" kind="string" label="Comment" value={core.comment} changed={core.comment !== d.comment} disabled={!!lock.disabled} onChange={set('comment')} meta={{ type: 'string', help: 'Free text shown next to the item.' }} />
      </div>
      <SettingsForm settings={d.settings} draft={draft} setDraft={setDraft} idPrefix="is" disabled={!!lock.disabled} scope={scope} />
      <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end', flexWrap: 'wrap' }}>
        <button type="button" className="btn" onClick={() => onDone(false)}>
          {dirty ? 'Discard' : 'Close'}
        </button>
        <button type="submit" className="btn btn-primary" disabled={!dirty || poolBad || busy || !!lock.disabled} title={lock.title}>
          {busy ? 'Saving…' : 'Save item'}
        </button>
      </div>
    </form>
  )
}

/// Editor of the production's own settings (description, actor pool, testing, general trace + the production class settings).
export function ProductionSettingsEditor({ ns, prod, onDone }: { ns: string; prod: string; onDone: () => void }) {
  const lock = useLock('HCMP_Config')
  const base = `/interop/${encodeURIComponent(ns)}/config/${encodeURIComponent(prod)}/settings`
  const d = useApi<ProdSettings>(base)
  if (d.error) return <ErrorBox text={d.error} />
  if (!d.data) return <Loading />
  return <ProdForm key={prod} d={d.data} base={base} lock={lock} onDone={onDone} />
}

function ProdForm({ d, base, lock, onDone }: { d: ProdSettings; base: string; lock: { disabled?: true; title?: string }; onDone: () => void }) {
  const [core, setCore] = useState({ description: d.description, actorPoolSize: String(d.actorPoolSize), testingEnabled: d.testingEnabled ? 1 : 0, logGeneralTraceEvents: d.logGeneralTraceEvents ? 1 : 0 })
  const [draft, setDraft] = useState<Record<string, unknown>>(() => initial(d.settings))
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const changes = changedSettings(d.settings, draft)
  const dirty = changes.length > 0 || core.description !== d.description || core.actorPoolSize !== String(d.actorPoolSize) || core.testingEnabled !== (d.testingEnabled ? 1 : 0) || core.logGeneralTraceEvents !== (d.logGeneralTraceEvents ? 1 : 0)
  const save = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await apiFetch(base, { method: 'PUT', body: JSON.stringify({ ...core, actorPoolSize: Number(core.actorPoolSize), settings: changes.map(({ name, value }) => ({ name, value })) }) })
      notify('Production settings saved. A running production applies them with "Update production".', 'Settings saved')
      onDone()
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <form onSubmit={save} style={box} aria-label="Production settings">
      <ErrorBox text={error} />
      <div className="card" style={{ padding: 16, ...row }}>
        <TypedField id="ps-desc" name="Description" kind="string" label="Description" value={core.description} changed={core.description !== d.description} disabled={!!lock.disabled} onChange={(v) => setCore({ ...core, description: String(v) })} meta={{ type: 'string', help: 'Description of the production.' }} />
        <TypedField id="ps-actor" name="ActorPoolSize" kind="integer" label="Actor pool size" value={core.actorPoolSize} changed={core.actorPoolSize !== String(d.actorPoolSize)} disabled={!!lock.disabled} onChange={(v) => setCore({ ...core, actorPoolSize: String(v) })} meta={{ type: 'integer', min: 0, help: 'Jobs shared by the business processes that have no pool of their own.' }} />
        <TypedField id="ps-test" name="TestingEnabled" kind="boolean" label="Testing enabled" value={core.testingEnabled} changed={core.testingEnabled !== (d.testingEnabled ? 1 : 0)} disabled={!!lock.disabled} onChange={(v) => setCore({ ...core, testingEnabled: v as number })} meta={{ type: 'boolean', help: 'Allows the Testing Service to send test messages to this production.' }} />
        <TypedField id="ps-trace" name="LogGeneralTraceEvents" kind="boolean" label="Log general trace events" value={core.logGeneralTraceEvents} changed={core.logGeneralTraceEvents !== (d.logGeneralTraceEvents ? 1 : 0)} disabled={!!lock.disabled} onChange={(v) => setCore({ ...core, logGeneralTraceEvents: v as number })} meta={{ type: 'boolean', help: 'Log trace events that belong to no particular item.' }} />
      </div>
      <SettingsForm settings={d.settings} draft={draft} setDraft={setDraft} idPrefix="pp" disabled={!!lock.disabled} />
      <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
        <button type="submit" className="btn btn-primary" disabled={!dirty || busy || !/^\d+$/.test(core.actorPoolSize) || !!lock.disabled} title={lock.title}>
          {busy ? 'Saving…' : 'Save production settings'}
        </button>
      </div>
    </form>
  )
}

const LABEL: Record<string, string> = { service: 'business service', process: 'business process', operation: 'business operation' }

/// Add an item of the given type: choose the class (searchable list of the namespace's classes), name it.
export function AddItemDialog({ ns, prod, type, onClose, onAdded }: { ns: string; prod: string; type: 'service' | 'process' | 'operation'; onClose: () => void; onAdded: (name: string) => void }) {
  const classes = useApi<{ name: string; description: string; adapter: string }[]>(`/interop/${encodeURIComponent(ns)}/config/${encodeURIComponent(prod)}/classes/${type}`)
  const [f, setF] = useState({ className: '', name: '', category: '', comment: '', poolSize: '1', enabled: false })
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const picked = classes.data?.find((c) => c.name === f.className)
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/interop/${encodeURIComponent(ns)}/config/${encodeURIComponent(prod)}/items`, { method: 'POST', body: JSON.stringify({ ...f, poolSize: Number(f.poolSize), enabled: f.enabled ? 1 : 0 }) })
      onAdded(f.name)
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }
  const ok = picked && f.name.trim() && /^\d+$/.test(f.poolSize)
  return (
    <Modal title={`Add ${LABEL[type]}`} onClose={onClose}>
      <form onSubmit={submit} style={box}>
        <ErrorBox text={error ?? classes.error} />
        <Field label="Class" id="ai-class">
          <input id="ai-class" className="input mono" list="ai-classes" value={f.className} autoComplete="off" spellCheck={false} placeholder={classes.data ? `Search ${classes.data.length} classes` : 'Loading…'} onChange={(e) => setF({ ...f, className: e.target.value, name: f.name || e.target.value.split('.').pop() || '' })} />
          <datalist id="ai-classes">{classes.data?.map((c) => <option key={c.name} value={c.name} />)}</datalist>
        </Field>
        {picked ? (
          <p className="dim" style={{ margin: 0, fontSize: 13 }}>
            {picked.description || 'No description.'} {picked.adapter ? `Adapter: ${picked.adapter}.` : ''}
          </p>
        ) : f.className ? (
          <p style={{ margin: 0, fontSize: 13, color: 'var(--danger)' }}>Not a {LABEL[type]} class of this namespace.</p>
        ) : null}
        <Field label="Name" id="ai-name">
          <input id="ai-name" className="input mono" value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} />
        </Field>
        <Field label="Category (optional)" id="ai-cat">
          <input id="ai-cat" className="input" value={f.category} onChange={(e) => setF({ ...f, category: e.target.value })} />
        </Field>
        <Field label="Comment (optional)" id="ai-comment">
          <input id="ai-comment" className="input" value={f.comment} onChange={(e) => setF({ ...f, comment: e.target.value })} />
        </Field>
        <Field label="Pool size" id="ai-pool">
          <input id="ai-pool" className="input mono" type="number" min={0} value={f.poolSize} onChange={(e) => setF({ ...f, poolSize: e.target.value })} />
        </Field>
        <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 14 }}>
          <input type="checkbox" checked={f.enabled} onChange={(e) => setF({ ...f, enabled: e.target.checked })} />
          Enabled (otherwise it is added switched off)
        </label>
        <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="btn btn-primary" disabled={!ok || busy}>
            {busy ? 'Adding…' : 'Add item'}
          </button>
        </div>
      </form>
    </Modal>
  )
}

/// Copy of an item (same class and settings) under a new name; the copy starts disabled.
export function CloneDialog({ ns, prod, item, onClose, onCloned }: { ns: string; prod: string; item: string; onClose: () => void; onCloned: (name: string) => void }) {
  const [name, setName] = useState(`${item}_copy`)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/interop/${encodeURIComponent(ns)}/config/${encodeURIComponent(prod)}/items/${encodeURIComponent(item)}/clone`, { method: 'POST', body: JSON.stringify({ name }) })
      onCloned(name)
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Modal title={`Clone ${item}`} onClose={onClose}>
      <form onSubmit={submit} style={box}>
        <ErrorBox text={error} />
        <p style={{ margin: 0, fontSize: 14 }}>The copy has the same class and settings as <span className="mono">{item}</span> and starts disabled.</p>
        <Field label="Name of the copy" id="cl-name">
          <input id="cl-name" className="input mono" value={name} onChange={(e) => setName(e.target.value)} />
        </Field>
        <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="btn btn-primary" disabled={!name.trim() || busy}>
            {busy ? 'Cloning…' : 'Clone item'}
          </button>
        </div>
      </form>
    </Modal>
  )
}

/// New, empty production class in the namespace (items are then added with Add item).
export function NewProductionDialog({ ns, onClose, onCreated }: { ns: string; onClose: () => void; onCreated: (name: string) => void }) {
  const [name, setName] = useState('')
  const [description, setDescription] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/interop/${encodeURIComponent(ns)}/productions`, { method: 'POST', body: JSON.stringify({ name: name.trim(), description }) })
      onCreated(name.trim())
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Modal title={`New production in ${ns}`} onClose={onClose}>
      <form onSubmit={submit} style={box}>
        <ErrorBox text={error} />
        <p style={{ margin: 0, fontSize: 14 }}>Creates an empty production class, stopped. Add its services, processes and operations with Add item, then start it.</p>
        <Field label="Class name (package.Name)" id="np-name">
          <input id="np-name" className="input mono" placeholder="Demo.MainProduction" value={name} onChange={(e) => setName(e.target.value)} autoFocus />
        </Field>
        <Field label="Description" id="np-desc">
          <input id="np-desc" className="input" value={description} onChange={(e) => setDescription(e.target.value)} />
        </Field>
        <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="btn btn-primary" disabled={!name.includes('.') || busy}>
            {busy ? 'Creating…' : 'Create production'}
          </button>
        </div>
      </form>
    </Modal>
  )
}

/// Enables interoperability in an existing namespace (%SYS never: IRIS does not run productions there).
export function EnableInteropDialog({ onClose, onDone }: { onClose: () => void; onDone: (ns: string) => void }) {
  const list = useApi<string[]>('/interop/enableable')
  const [ns, setNs] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const pick = ns || list.data?.[0] || ''
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await apiFetch('/interop/enable', { method: 'POST', body: JSON.stringify({ namespace: pick }) })
      onDone(pick)
    } catch (err) {
      setError(errText(err))
      setBusy(false)
    }
  }
  return (
    <Modal title="Enable interoperability" onClose={onClose}>
      <form onSubmit={submit} style={box}>
        <ErrorBox text={error ?? list.error} />
        {!list.data && !list.error && <Loading />}
        {list.data?.length === 0 && <p style={{ margin: 0, fontSize: 14 }}>Every namespace is already enabled (%SYS cannot be: IRIS does not run productions there).</p>}
        {!!list.data?.length && (
          <>
            <p style={{ margin: 0, fontSize: 14 }}>
              Adds the interoperability mappings and globals to the namespace, as the installer does; its code and data are not touched. It can take a
              minute. %SYS is not listed: IRIS does not run productions there.
            </p>
            <Field label="Namespace" id="en-ns">
              <select id="en-ns" className="input mono" value={pick} onChange={(e) => setNs(e.target.value)}>
                {list.data.map((n) => (
                  <option key={n}>{n}</option>
                ))}
              </select>
            </Field>
          </>
        )}
        <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="btn btn-primary" disabled={!pick || busy}>
            {busy ? 'Enabling…' : 'Enable'}
          </button>
        </div>
      </form>
    </Modal>
  )
}
