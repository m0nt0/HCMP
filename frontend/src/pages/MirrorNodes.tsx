import { useEffect, useMemo, useState, type FormEvent } from 'react'
import { notify, notifyError } from '../components/Notice'
import { CrudListPage } from '../components/CrudListPage'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { RelTime, StatusPill, type Tone } from '../components/ui'
import { apiFetch } from '../lib/apiClient'
import { restCrud } from '../lib/crudApis'

// Mirror -> Nodes (M4): registry of the other mirror members HCMP syncs to. The password is
// write-only: the API never returns it, so the edit form leaves it blank ("blank = keep").

interface Node {
  id: string
  hostname: string
  webServerPort: number
  useHttps: number
  username: string
  hasPassword: number
  mirrorMemberName: string
  mirrorRole: string
  state: string
  lastSeenUTC: string
  lastSyncStatus: string
}
interface Suggestion {
  memberName: string
  role: string
  type: string
  address: string
  registered: number
}

const input = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
} as const

const stateTone = (s: string): Tone =>
  /^(ok|ready|installed|online|success|synced)/i.test(s) ? 'success' : /needs|pending|warn/i.test(s) ? 'warning' : /fail|error|unreach|down/i.test(s) ? 'danger' : 'neutral'

/// Add a node pre-filled from a detected mirror member: only credentials (and the gateway port) are missing.
function AddFromSuggestion({ s, onClose, onDone }: { s: Suggestion; onClose: () => void; onDone: () => void }) {
  const [v, setV] = useState({ hostname: s.address, webServerPort: '80', username: '', password: '' })
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    try {
      const node = await apiFetch<Node>('/nodes', { method: 'POST', body: JSON.stringify({ ...v, mirrorMemberName: s.memberName }) })
      await apiFetch(`/nodes/${node.id}/test`, { method: 'POST' })
      onDone()
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
      setBusy(false)
    }
  }
  const field = (key: keyof typeof v, label: string, type = 'text') => (
    <label style={{ display: 'flex', flexDirection: 'column', gap: 5, fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
      {label}
      {/* the node's credentials, not the admin's own saved login */}
      <input type={type} autoComplete={type === 'password' ? 'new-password' : 'off'} value={v[key]} onChange={(e) => setV({ ...v, [key]: e.target.value })} style={input} />
    </label>
  )
  return (
    <Modal title={`Add ${s.memberName}`} onClose={onClose}>
      <form onSubmit={submit} style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
        {error && (
          <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
            <InfoIcon />
            <span>{error}</span>
          </div>
        )}
        <span style={{ fontSize: 12, color: 'var(--text-dim)' }}>
          The address shown is the member's mirror address; use the host and port of its Web Gateway if they differ.
        </span>
        {field('hostname', 'Host (Web Gateway)')}
        {field('webServerPort', 'Web Gateway port')}
        {field('username', 'IRIS username')}
        {field('password', 'IRIS password', 'password')}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="btn btn-primary" disabled={busy}>
            {busy ? 'Adding…' : 'Add and test'}
          </button>
        </div>
      </form>
    </Modal>
  )
}

export function MirrorNodesPage() {
  const [suggestions, setSuggestions] = useState<Suggestion[]>([])
  const [adding, setAdding] = useState<Suggestion | null>(null)
  const [version, setVersion] = useState(0) // remounts the CRUD list after an add
  const api = useMemo(() => restCrud<Node>('/nodes'), [])

  useEffect(() => {
    apiFetch<Suggestion[]>('/nodes/suggestions').then(setSuggestions).catch(() => setSuggestions([]))
  }, [version])

  const open = suggestions.filter((s) => !s.registered)
  return (
    <>
      {open.length > 0 && (
        <div role="status" className="callout" style={{ background: 'var(--warning-soft)', borderColor: 'var(--warning)', color: 'var(--text)', flexWrap: 'wrap', gap: 10, alignItems: 'center' }}>
          <InfoIcon />
          <span>Mirror members detected that are not registered yet:</span>
          {open.map((s) => (
            <button key={s.memberName} className="btn"  onClick={() => setAdding(s)}>
              Add {s.memberName} ({s.role})
            </button>
          ))}
        </div>
      )}
      <CrudListPage<Node>
        needs="HCMP_Mirror"
        key={version}
        breadcrumb="Mirror / Nodes"
        title="Mirror Nodes"
        description="The other mirror members HCMP syncs configuration to. A node is installed when its HCMP health endpoint answers; passwords are stored encrypted and never shown again."
        createLabel="+ Add node"
        api={api}
        rowKey={(r) => r.id}
        columns={[
          { key: 'hostname', label: 'Host', mono: true },
          { key: 'webServerPort', label: 'Port', mono: true },
          { key: 'mirrorMemberName', label: 'Member' },
          { key: 'mirrorRole', label: 'Role' },
          { key: 'state', label: 'HCMP', render: (r) => <StatusPill tone={stateTone(r.state)}>{r.state}</StatusPill> },
          { key: 'lastSeenUTC', label: 'Last seen', render: (r) => <RelTime value={r.lastSeenUTC} />, text: (r) => r.lastSeenUTC },
          { key: 'lastSyncStatus', label: 'Last status', render: (r) => (r.lastSyncStatus ? <StatusPill tone={stateTone(r.lastSyncStatus)}>{r.lastSyncStatus}</StatusPill> : <span className="dim">-</span>) },
        ]}
        fields={[
          { key: 'hostname', label: 'Host (Web Gateway)', placeholder: 'e.g. node2.example.com' },
          { key: 'webServerPort', label: 'Web Gateway port', type: 'number' },
          { key: 'useHttps', label: 'Use HTTPS', type: 'checkbox' },
          { key: 'sslConfig', label: 'Client SSL/TLS configuration (for HTTPS)', refKind: 'sslConfig', refLocal: true },
          { key: 'username', label: 'IRIS username' },
          { key: 'password', label: 'IRIS password (leave blank on edit to keep the stored one)', type: 'password' },
        ]}
        extraRowActions={(row, reload) => (
          <>
          {row.state === 'NeedsInstall' && (
            <button
              className="btn btn-primary"
              onClick={async () => {
                try {
                  // installs through the node's Atelier API with the stored credentials, else your login (%ZHCMP.Install.Remote)
                  const r = await apiFetch<{ ok: boolean; error?: string; log: string[] }>(`/nodes/${row.id}/install`, { method: 'POST' })
                  if (!r.ok) throw new Error(r.error || 'Install failed')
                  notify(r.log.join('\n'), `HCMP installed on ${row.hostname}`)
                } catch (e) {
                  notifyError(e, 'Install failed')
                }
                reload()
              }}
            >
              Install HCMP
            </button>
          )}
          <button
            className="btn"
            onClick={async () => {
              try {
                const r = await apiFetch<Node & { ok: boolean; error?: string }>(`/nodes/${row.id}/test`, { method: 'POST' })
                notify(r.ok ? `HCMP answers on ${row.hostname}, role ${r.mirrorRole}.` : `Connection failed: ${r.error}`, 'Test connection', r.ok ? 'info' : 'error')
              } catch (e) {
                notifyError(e, 'Test connection')
              }
              reload()
            }}
          >
            Test
          </button>
          </>
        )}
      />
      {adding && (
        <AddFromSuggestion
          s={adding}
          onClose={() => setAdding(null)}
          onDone={() => {
            setAdding(null)
            setVersion((n) => n + 1)
          }}
        />
      )}
    </>
  )
}
