import { useEffect, useId, useState, type KeyboardEvent } from 'react'
import { apiFetch } from '../lib/apiClient'
import { REF_KINDS, type RefItem, type RefKind, parseList, rank, refPath, scopeSize } from '../lib/refKinds'
import { useTarget } from '../lib/target'

/// Combobox over the existing objects of ONE kind (lib/refKinds.ts: kind -> its single list endpoint). `kind` is required on
/// purpose: there is no generic mode. Lists are fetched on first focus and cached per instance + endpoint; a kind the user may
/// not list (403) or any failed fetch degrades to a plain text input without an error. Free text stays possible: the field
/// warns when the name does not exist, unless `create` (noun of what gets created) marks a new name as legitimate.
/// `multi`: chips over a comma-separated string (same wire format as the plain text field); `perm`: multi tokens are NAME:PERM.
const cache = new Map<string, Promise<RefItem[] | null>>()
/// Called after a create/edit/delete so the next focus sees the change.
export const invalidateRefs = () => cache.clear()

export interface RefProps {
  kind: RefKind
  value: string
  onChange: (v: string) => void
  id?: string
  multi?: boolean
  perm?: string
  scope?: string[]
  /// the list of THIS instance even while another one is selected (node registry, instance form)
  local?: boolean
  create?: string
  disabled?: boolean
  placeholder?: string
  ariaLabel?: string
  required?: boolean
  className?: string
}

export function RefInput({ kind, value, onChange, id, multi, perm, scope = [], local, create, disabled, placeholder, ariaLabel, required, className = 'input' }: RefProps) {
  const uid = useId()
  const base = id ?? uid
  const target = useTarget().selected?.id ?? null
  const usable = scope.length >= scopeSize(kind) && scope.every(Boolean)
  const key = `${local ? '' : (target ?? '')}|${usable ? refPath(kind, scope) : ''}`
  const [items, setItems] = useState<RefItem[] | null | undefined>(undefined) // undefined = not requested yet, null = plain text
  const [open, setOpen] = useState(false)
  const [active, setActive] = useState(-1)
  const [q, setQ] = useState('')
  useEffect(() => setItems(undefined), [key]) // another instance or scope: fetch again on next focus

  const request = () => {
    if (items !== undefined || !usable) return
    if (!cache.has(key)) cache.set(key, apiFetch<unknown>(refPath(kind, scope), undefined, local).then((raw) => REF_KINDS[kind].items(raw), () => null))
    const k = key
    void cache.get(k)!.then((r) => setItems((cur) => (cur === undefined ? r : cur)))
  }

  const chosen = multi ? parseList(value) : []
  const nameOf = (t: string) => (perm ? t.split(':')[0] : t)
  const text = multi ? q : value
  const typed = (perm ? text.split(':')[0] : text).trim()
  const exists = (n: string) => !!items?.some((i) => i.name.toLowerCase() === n.toLowerCase())
  const options: (RefItem & { isNew?: boolean })[] = items
    ? [
        ...rank(items.filter((i) => !chosen.some((c) => nameOf(c) === i.name)), typed).slice(0, 50),
        ...(create && typed && !exists(typed) ? [{ name: typed, hint: 'new', isNew: true }] : []),
      ]
    : []
  const unknown = (n: string) => !!items && !create && !!n.trim() && !exists(n)
  const warn = multi ? chosen.filter((c) => unknown(nameOf(c))) : unknown(value) && !(open && options.length) ? [value] : []
  const noun = REF_KINDS[kind].noun
  const optId = (i: number) => `${base}-o${i}`

  const add = (tok: string) => {
    const t = tok.trim()
    if (t && !chosen.includes(t)) onChange([...chosen, t].join(','))
    setQ('')
  }
  const pick = (o: RefItem) => {
    if (multi) add(perm ? `${o.name}:${perm}` : o.name)
    else {
      onChange(o.name)
      setOpen(false)
    }
    setActive(-1)
  }
  const type = (v: string) => {
    request()
    setOpen(true)
    setActive(-1)
    if (!multi) return onChange(v)
    if (v.includes(',')) {
      const parts = v.split(',')
      parts.slice(0, -1).forEach(add)
      setQ(parts[parts.length - 1])
    } else setQ(v)
  }
  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      request()
      setOpen(true)
      const n = options.length
      if (n) setActive((a) => (e.key === 'ArrowDown' ? (a + 1) % n : (a - 1 + n) % n))
    } else if (e.key === 'Enter') {
      if (open && active >= 0 && options[active]) {
        e.preventDefault()
        pick(options[active])
      } else if (multi && q.trim()) {
        e.preventDefault()
        add(q)
      }
    } else if (e.key === 'Escape' && open) {
      e.stopPropagation() // closes the list, not the surrounding dialog
      setOpen(false)
    } else if (e.key === 'Backspace' && multi && !q && chosen.length) onChange(chosen.slice(0, -1).join(','))
  }
  const onBlur = () => {
    setOpen(false)
    if (multi && q.trim()) add(q)
  }

  const input = (
    <input
      id={base}
      role="combobox"
      aria-expanded={open && options.length > 0}
      aria-controls={`${base}-l`}
      aria-autocomplete="list"
      aria-activedescendant={open && active >= 0 ? optId(active) : undefined}
      aria-label={ariaLabel}
      aria-describedby={warn.length ? `${base}-w` : undefined}
      aria-invalid={warn.length > 0 || undefined}
      className={multi ? undefined : className}
      autoComplete="off"
      spellCheck={false}
      disabled={disabled}
      required={required && (!multi || chosen.length === 0)}
      placeholder={placeholder}
      value={text}
      onFocus={() => {
        request()
        setOpen(true)
      }}
      onBlur={onBlur}
      onChange={(e) => type(e.target.value)}
      onKeyDown={onKeyDown}
    />
  )
  return (
    <div className="ref">
      {multi ? (
        <div className={`${className} ref-box`} onClick={(e) => (e.target as HTMLElement).closest('.ref-box')?.querySelector('input')?.focus()}>
          {chosen.map((c) => (
            <span key={c} className={`chip mono${unknown(nameOf(c)) ? ' chip-warn' : ''}`} title={unknown(nameOf(c)) ? `No ${noun} named ${nameOf(c)}` : undefined}>
              {c}
              {!disabled && (
                <button type="button" aria-label={`Remove ${c}`} onMouseDown={(e) => e.preventDefault()} onClick={() => onChange(chosen.filter((x) => x !== c).join(','))}>
                  ✕
                </button>
              )}
            </span>
          ))}
          {input}
        </div>
      ) : (
        input
      )}
      {open && options.length > 0 && (
        <ul id={`${base}-l`} role="listbox" className="ref-list" aria-label={noun}>
          {options.map((o, i) => (
            <li key={o.name} id={optId(i)} role="option" aria-selected={i === active} className="ref-opt" onMouseDown={(e) => e.preventDefault()} onClick={() => pick(o)} onMouseMove={() => setActive(i)}>
              <span className="mono">{o.name}</span>
              {o.hint && <span className="ref-hint">{o.isNew ? `new ${create}` : o.hint}</span>}
            </li>
          ))}
        </ul>
      )}
      {warn.length > 0 && (
        <span id={`${base}-w`} className="ref-warn" role="status">
          No {noun} named {warn.map((w) => `'${nameOf(w)}'`).join(', ')}.
        </span>
      )}
    </div>
  )
}
