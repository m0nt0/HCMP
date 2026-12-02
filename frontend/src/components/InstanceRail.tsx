import { useRef, useState, type KeyboardEvent } from 'react'
import { can } from '../lib/authzGate'
import { instanceLabel, tileText, useTarget, type Health } from '../lib/target'
import { AddInstance } from './AddInstance'
import { InstanceLogin, useInstanceActions } from './InstanceAccess'
import { RowMenu } from './ui'
import { HomeIcon } from './icons'

const healthText: Record<Health, string> = {
  checking: 'checking',
  ok: 'online',
  auth: 'your account is not valid there',
  missing: 'HCMP not found',
  down: 'unreachable',
}
const healthColor: Record<Health, string> = {
  checking: 'var(--text-faint)',
  ok: 'var(--success)',
  auth: 'var(--warning)',
  missing: 'var(--warning)',
  down: 'var(--danger)',
}

/// Instances HCMP manages: "This instance" + every registered node. Selecting one switches the whole portal to it.
/// variant "rail" = the narrow icon column on desktop, "list" = the same entries as a labelled list inside the phone drawer.
export function InstanceRail({ variant }: { variant: 'rail' | 'list' }) {
  const { instances, health, localName, localMe, selected, select } = useTarget()
  const [adding, setAdding] = useState(false)
  const [loginTo, setLoginTo] = useState<string | null>(null) // instance whose account check failed: ask for its login
  const actions = useInstanceActions()
  const root = useRef<HTMLDivElement>(null)
  const canAdd = can(localMe, 'HCMP_Mirror')

  const entries = [
    { id: null as string | null, label: 'This instance', detail: localName, short: '', state: 'ok' as Health, plain: false },
    ...instances.map((i) => ({
      id: i.id as string | null,
      label: instanceLabel(i),
      detail: `${i.hostname}:${i.webServerPort} ${i.useHttps ? 'https' : 'http'}`,
      short: tileText(instanceLabel(i)),
      state: (health[i.id] ?? 'checking') as Health,
      plain: !i.useHttps,
    })),
  ]

  // roving focus: arrows move between the entries (and the + button), Enter/Space selects
  const onKeyDown = (e: KeyboardEvent) => {
    if (!['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(e.key)) return
    const items = [...(root.current?.querySelectorAll<HTMLElement>('[data-rail-item]') ?? [])]
    const at = items.indexOf(document.activeElement as HTMLElement)
    const next = e.key === 'Home' ? 0 : e.key === 'End' ? items.length - 1 : (at + (e.key === 'ArrowDown' ? 1 : -1) + items.length) % items.length
    e.preventDefault()
    items[next]?.focus()
  }

  return (
    <>
      <div ref={root} className={`instance-${variant}`} role="group" aria-label="Instances" onKeyDown={onKeyDown}>
        {variant === 'list' && <div className="instance-heading">Instances</div>}
        {entries.map((en) => {
          const active = (selected?.id ?? null) === en.id
          const title = `${en.label}${en.detail ? ` (${en.detail})` : ''}${en.id ? ` - ${healthText[en.state]}` : ''}${en.plain ? ' - plain http' : ''}`
          const inst = instances.find((i) => i.id === en.id)
          const tile = (extra: Record<string, unknown> = {}, onClick?: () => void) => (
            <button
              key={en.id ?? 'local'}
              data-rail-item
              className={`instance-item${active ? ' active' : ''}${en.id ? ' remote' : ''}`}
              aria-current={active ? 'true' : undefined}
              aria-label={`${en.label}${en.id ? `, ${healthText[en.state]}` : ''}${active ? ', selected' : ''}`}
              title={title}
              tabIndex={active ? 0 : -1}
              {...extra}
              onClick={
                onClick ??
                (() => {
                  select(en.id)
                  if (en.id && en.state === 'auth') setLoginTo(en.id)
                })
              }
            >
              <span className="instance-tile" aria-hidden="true">
                {en.id ? en.short : <HomeIcon width={18} height={18} />}
                <span className="instance-dot" style={{ background: healthColor[en.state] }} />
              </span>
              {variant === 'list' && (
                <span className="instance-text">
                  <span>{en.label}</span>
                  <span className="instance-sub">{en.id ? `${healthText[en.state]}${en.plain ? ' · http' : ''}` : localName}</span>
                </span>
              )}
            </button>
          )
          if (!inst) return tile()
          // a remote tile: click selects it, a click on the SELECTED tile (or right-click / Menu key) opens its menu
          return (
            <RowMenu
              key={en.id}
              label={`${en.label} actions`}
              side="right"
              trigger={({ ref, toggle, onContextMenu, ...aria }) =>
                tile({ ref, onContextMenu, ...aria }, () => {
                  if (!active) {
                    select(en.id)
                    if (en.state === 'auth') setLoginTo(en.id)
                  } else toggle()
                })
              }
            >
              <div className="rowmenu-head" role="presentation">
                <strong>{en.label}</strong>
                <span className="mono">{en.detail}</span>
              </div>
              {actions.items(inst)}
            </RowMenu>
          )
        })}
        <button
          data-rail-item
          className="instance-item instance-add"
          title={canAdd ? 'Add an instance' : 'Requires HCMP_Mirror:USE'}
          aria-label="Add an instance"
          disabled={!canAdd}
          onClick={() => setAdding(true)}
          tabIndex={-1}
        >
          <span className="instance-tile" aria-hidden="true">+</span>
          {variant === 'list' && <span className="instance-text">Add an instance</span>}
        </button>
      </div>
      {adding && <AddInstance onClose={() => setAdding(false)} />}
      {actions.dialogs}
      {loginTo && instances.some((i) => i.id === loginTo) && (
        <InstanceLogin instance={instances.find((i) => i.id === loginTo)!} onClose={() => setLoginTo(null)} rejected />
      )}
    </>
  )
}
