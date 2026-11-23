import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { apiFetch } from '../lib/apiClient'
import { useNarrow } from '../lib/useNarrow'
import type { RefKind } from '../lib/refKinds'
import { RefInput } from './RefInput'

/// Typed config forms (redesign wave B1). Field kinds come from the IRIS classes via GET /config-meta/:area
/// (%ZHCMP.Portal.ConfigMeta); a page only supplies optional groups/labels/units. Used by GenericConfig + SecuritySettings.

export interface FieldMeta {
  type: 'boolean' | 'integer' | 'enum' | 'string'
  min?: number
  max?: number
  values?: string[]
  labels?: string[]
  help?: string
  restart?: boolean
}
export type Meta = Record<string, FieldMeta>
export type Values = Record<string, unknown>
export interface Group {
  title: string
  help?: string
  keys: string[]
}
/// Per-page presentation. `bool` = keys IRIS types as string/integer but that are 0/1 flags.
export interface FormMap {
  groups?: Group[]
  labels?: Record<string, string>
  units?: Record<string, string>
  bool?: string[]
  /// keys that are never shown (default: internal bookkeeping properties, see HIDDEN)
  hide?: string[]
  /// false = fields outside `groups` are not shown at all (default: collapsed "Advanced")
  advanced?: boolean
  /// string keys whose value is the name of an existing object (see RefSpec)
  refs?: Record<string, RefSpec>
}

/// A string setting that names an existing object of `kind` (search dropdown); `scope` for namespace/production-scoped kinds.
export interface RefSpec {
  kind: RefKind
  multi?: boolean
  scope?: string[]
}

export const HIDDEN = /^(Name|CPFFile|CPFName|Comments|Flags|SectionHeader|Version\w*|\w+Present)$/

/// null while loading (render nothing yet, so fields do not flip from text to switch).
export function useConfigMeta(area: string): Meta | null {
  const [meta, setMeta] = useState<Meta | null>(null)
  useEffect(() => {
    apiFetch<{ props: Meta }>(`/config-meta/${area}`)
      .then((r) => setMeta(r.props))
      .catch(() => setMeta({})) // without metadata every field degrades to a text input
  }, [area])
  return meta
}

/// "ShutdownTimeout" -> "Shutdown timeout"; acronyms keep their case.
export function humanize(key: string): string {
  const words = key.replace(/([a-z0-9])([A-Z])/g, '$1 $2').replace(/([A-Z]+)([A-Z][a-z])/g, '$1 $2').split(' ')
  return words.map((w, i) => (i === 0 || (w.length > 1 && w === w.toUpperCase()) ? w : w.toLowerCase())).join(' ')
}

type Kind = 'boolean' | 'integer' | 'enum' | 'string'
const kindOf = (key: string, m: FieldMeta | undefined, map: FormMap): Kind => (map.bool?.includes(key) ? 'boolean' : (m?.type ?? 'string'))
const isOn = (v: unknown) => v === true || v === 1 || v === '1' || v === 'true'

function invalid(kind: Kind, m: FieldMeta | undefined, v: unknown): boolean {
  if (kind !== 'integer') return false
  const s = String(v ?? '').trim()
  if (s === '') return false
  const n = Number(s)
  return !Number.isInteger(n) || (m?.min != null && n < m.min) || (m?.max != null && n > m.max)
}

/// Wire value: integers/booleans go out as numbers (what the PUT handlers always accepted), the rest as typed.
const wire = (kind: Kind, v: unknown) => (kind === 'boolean' ? (isOn(v) ? 1 : 0) : kind === 'integer' && String(v ?? '').trim() !== '' ? Number(v) : v)

/// One labelled control. Layout: label + raw key (+ restart/changed markers), control (+unit), help.
export function Field({
  id,
  name,
  meta,
  kind,
  label,
  unit,
  value,
  changed,
  disabled,
  onChange,
  refSpec,
}: {
  id: string
  name: string
  meta?: FieldMeta
  kind: Kind
  label: string
  unit?: string
  value: unknown
  changed: boolean
  disabled?: boolean
  onChange: (v: unknown) => void
  refSpec?: RefSpec
}) {
  const bad = invalid(kind, meta, value)
  const border = bad ? 'var(--danger)' : changed ? 'var(--accent)' : 'var(--border-strong)'
  const helpId = `${id}-h`
  const str = String(value ?? '')
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 6, minWidth: 0 }}>
      <label htmlFor={id} style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '2px 8px', fontSize: 14, fontWeight: 500 }}>
        {label}
        <span className="mono" style={{ fontSize: 12, fontWeight: 400, color: 'var(--text-faint)' }}>
          {name}
        </span>
        {meta?.restart ? <span style={{ fontSize: 12, fontWeight: 400, color: 'var(--warning)' }}>restart</span> : null}
        {changed ? <span style={{ fontSize: 12, fontWeight: 400, color: 'var(--accent-text)' }}>changed</span> : null}
      </label>
      {kind === 'boolean' ? (
        <div style={{ display: 'flex', alignItems: 'center', gap: 10, minHeight: 40 }}>
          <button
            id={id}
            type="button"
            role="switch"
            aria-checked={isOn(value)}
            aria-describedby={helpId}
            disabled={disabled}
            onClick={() => onChange(isOn(value) ? 0 : 1)}
            style={{
              width: 44,
              height: 26,
              borderRadius: 999,
              border: `1px solid ${changed ? 'var(--accent)' : 'transparent'}`,
              padding: 2,
              display: 'flex',
              justifyContent: isOn(value) ? 'flex-end' : 'flex-start',
              background: isOn(value) ? 'var(--accent)' : 'var(--text-faint)',
              cursor: disabled ? 'not-allowed' : 'pointer',
              flex: 'none',
            }}
          >
            <span style={{ width: 20, height: 20, borderRadius: '50%', background: isOn(value) ? 'var(--on-accent)' : 'var(--surface)' }} />
          </button>
          <span style={{ fontSize: 14, color: 'var(--text-dim)' }}>{isOn(value) ? 'On' : 'Off'}</span>
        </div>
      ) : kind === 'enum' && meta?.values ? (
        <select
          id={id}
          className="input"
          aria-describedby={helpId}
          disabled={disabled}
          value={str}
          onChange={(e) => onChange(e.target.value)}
          style={{ borderColor: border }}
        >
          {!meta.values.includes(str) && <option value={str}>{str === '' ? '(none)' : str}</option>}
          {meta.values.map((v, i) => (
            <option key={v} value={v}>
              {meta.labels?.[i] || v || '(none)'}
            </option>
          ))}
        </select>
      ) : refSpec && kind === 'string' ? (
        <RefInput id={id} kind={refSpec.kind} multi={refSpec.multi} scope={refSpec.scope} disabled={disabled} value={str} onChange={onChange} />
      ) : (
        <div style={{ display: 'flex', alignItems: 'center', borderRadius: 'var(--radius-sm)', border: `1px solid ${border}`, minHeight: 40 }}>
          <input
            id={id}
            className="input"
            type={kind === 'integer' ? 'number' : 'text'}
            min={meta?.min}
            max={meta?.max}
            step={kind === 'integer' ? 1 : undefined}
            aria-invalid={bad}
            aria-describedby={helpId}
            disabled={disabled}
            value={str}
            onChange={(e) => onChange(e.target.value)}
            style={{ flex: 1, minWidth: 0, border: 0 }}
          />
          {unit ? <span style={{ padding: '0 12px', color: 'var(--text-dim)', fontSize: 14 }}>{unit}</span> : null}
        </div>
      )}
      <span id={helpId} style={{ fontSize: 13, lineHeight: 1.4, color: bad ? 'var(--danger)' : 'var(--text-dim)' }}>
        {bad ? `Enter a whole number${meta?.min != null ? ` from ${meta.min}` : ''}${meta?.max != null ? ` to ${meta.max}` : ''}.` : meta?.help}
      </span>
    </div>
  )
}

const grid = { display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(min(300px, 100%), 1fr))', gap: '20px 28px', padding: 20 } as const

/// Plain list of fields (no groups, no save bar): used inside the list-edit modal.
export function FieldList({
  keys,
  meta,
  map = {},
  draft,
  base,
  setDraft,
  idPrefix,
  disabledKeys = [],
}: {
  keys: string[]
  meta: Meta
  map?: FormMap
  draft: Values
  base: Values
  setDraft: (fn: (d: Values) => Values) => void
  idPrefix: string
  disabledKeys?: string[]
}) {
  return (
    <>
      {keys.map((k) => (
        <Field
          key={k}
          id={`${idPrefix}-${k}`}
          name={k}
          meta={meta[k]}
          kind={kindOf(k, meta[k], map)}
          label={map.labels?.[k] ?? humanize(k)}
          unit={map.units?.[k]}
          value={draft[k]}
          changed={String(draft[k] ?? '') !== String(base[k] ?? '')}
          disabled={disabledKeys.includes(k)}
          refSpec={map.refs?.[k]}
          onChange={(v) => setDraft((d) => ({ ...d, [k]: v }))}
        />
      ))}
    </>
  )
}

/// Changed fields only, typed for the wire.
export function changedFields(draft: Values, base: Values, meta: Meta, map: FormMap): Values {
  const out: Values = {}
  for (const k of Object.keys(draft)) if (String(draft[k] ?? '') !== String(base[k] ?? '')) out[k] = wire(kindOf(k, meta[k], map), draft[k])
  return out
}

export const visibleKeys = (values: Values, map: FormMap) => Object.keys(values).filter((k) => !HIDDEN.test(k) && !map.hide?.includes(k))

/// The whole page body: groups, Advanced, sticky save bar, leave-guard.
export function ConfigForm({
  values,
  meta,
  map = {},
  save,
  lock,
  idPrefix = 'f',
}: {
  values: Values
  meta: Meta
  map?: FormMap
  /// receives ONLY the changed fields; throw to report an error
  save: (changed: Values) => Promise<void>
  lock?: { disabled?: boolean; title?: string }
  idPrefix?: string
}) {
  const [base, setBase] = useState<Values>(values)
  const [draft, setDraft] = useState<Values>(values)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const narrow = useNarrow()
  const padX = narrow ? 16 : 32 // = .content padding, so the bar spans the full width
  const padY = narrow ? 16 : 28

  const changed = useMemo(() => changedFields(draft, base, meta, map), [draft, base, meta, map])
  const n = Object.keys(changed).length
  const restart = Object.keys(changed).filter((k) => meta[k]?.restart).length
  const bad = Object.keys(changed).filter((k) => invalid(kindOf(k, meta[k], map), meta[k], draft[k])).length

  // Leaving with unsaved edits: tab close/reload, and in-app links (HashRouter has no blocker API).
  useEffect(() => {
    if (n === 0) return
    const beforeUnload = (e: BeforeUnloadEvent) => e.preventDefault()
    const onClick = (e: MouseEvent) => {
      const a = (e.target as Element).closest?.('a[href^="#"]')
      if (a && !confirm(`You have ${n} unsaved change${n === 1 ? '' : 's'}. Leave this page and lose them?`)) {
        e.preventDefault()
        e.stopPropagation()
      }
    }
    window.addEventListener('beforeunload', beforeUnload)
    document.addEventListener('click', onClick, true)
    return () => {
      window.removeEventListener('beforeunload', beforeUnload)
      document.removeEventListener('click', onClick, true)
    }
  }, [n])

  const keys = visibleKeys(values, map)
  const groups: Group[] = map.groups
    ? map.groups.map((g) => ({ ...g, keys: g.keys.filter((k) => keys.includes(k)) })).filter((g) => g.keys.length)
    : [{ title: 'Settings', keys }]
  const grouped = new Set(groups.flatMap((g) => g.keys))
  const rest = map.groups && map.advanced !== false ? keys.filter((k) => !grouped.has(k)) : []

  const doSave = async () => {
    setBusy(true)
    setMsg(null)
    try {
      await save(changed)
      setBase(draft)
      setMsg({ ok: true, text: `Saved ${n} change${n === 1 ? '' : 's'}.${restart ? ` ${restart} need${restart === 1 ? 's' : ''} a restart to take effect.` : ''}` })
    } catch (err) {
      setMsg({ ok: false, text: err instanceof Error ? err.message : String(err) })
    } finally {
      setBusy(false)
    }
  }

  const fields = (ks: string[]) => (
    <FieldList keys={ks} meta={meta} map={map} draft={draft} base={base} setDraft={(fn) => { setMsg(null); setDraft(fn) }} idPrefix={idPrefix} />
  )
  const section = (title: string, help: ReactNode, ks: string[]) => (
    <section key={title} className="card">
      <div style={{ padding: '16px 20px', borderBottom: '1px solid var(--border)' }}>
        <h2 style={{ fontSize: 18 }}>{title}</h2>
        {help && <p style={{ margin: '4px 0 0', fontSize: 14, color: 'var(--text-dim)' }}>{help}</p>}
      </div>
      <div style={grid}>{fields(ks)}</div>
    </section>
  )

  return (
    <>
      {groups.map((g) => section(g.title, g.help, g.keys))}
      {rest.length > 0 && (
        <details className="card" style={{ padding: '16px 20px' }}>
          <summary style={{ cursor: 'pointer', fontSize: 18, fontWeight: 600 }}>
            Advanced <span style={{ fontSize: 14, fontWeight: 400, color: 'var(--text-dim)' }}>- {rest.length} rarely changed settings</span>
          </summary>
          <div style={{ ...grid, padding: '20px 0 4px' }}>{fields(rest)}</div>
        </details>
      )}
      {(n > 0 || msg) && (
        <div
          role="status"
          style={{
            position: 'sticky',
            bottom: -padY,
            margin: `0 -${padX}px -${padY}px`,
            display: 'flex',
            flexWrap: 'wrap',
            justifyContent: 'space-between',
            alignItems: 'center',
            gap: 12,
            padding: `14px ${padX}px`,
            background: 'var(--surface)',
            borderTop: '1px solid var(--border-strong)',
            zIndex: 5,
          }}
        >
          <span style={{ fontSize: 15, minWidth: 0 }}>
            {n > 0 && (
              <>
                <b>
                  {n} unsaved change{n === 1 ? '' : 's'}
                </b>
                {restart > 0 && <span style={{ color: 'var(--warning)' }}> · {restart} need{restart === 1 ? 's' : ''} a restart</span>}
                {bad > 0 && <span style={{ color: 'var(--danger)' }}> · {bad} invalid</span>}
              </>
            )}
            {msg && (
              <span style={{ display: 'block', color: msg.ok ? 'var(--success)' : 'var(--danger)', overflowWrap: 'anywhere' }}>{msg.text}</span>
            )}
          </span>
          {n > 0 && (
            <div style={{ display: 'flex', gap: 10 }}>
              <button type="button" className="btn btn-ghost" disabled={busy} onClick={() => { setDraft(base); setMsg(null) }}>
                Discard
              </button>
              <button type="button" className="btn btn-primary" disabled={busy || bad > 0 || lock?.disabled} title={lock?.title} onClick={doSave}>
                {busy ? 'Saving…' : `Save ${n} change${n === 1 ? '' : 's'}`}
              </button>
            </div>
          )}
        </div>
      )}
    </>
  )
}
