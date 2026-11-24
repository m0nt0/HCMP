import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { AddInstance } from '../components/AddInstance'
import { DataTable } from '../components/DataTable'
import { useInstanceActions } from '../components/InstanceAccess'
import { PageHeader, RowMenu, StatusPill, type Tone } from '../components/ui'
import { Modal } from '../components/Modal'
import { notify, notifyError } from '../components/Notice'
import { RefInput } from '../components/RefInput'
import { apiFetch, remoteUser } from '../lib/apiClient'
import { useAuth } from '../lib/auth'
import { can } from '../lib/authzGate'
import { ErrorBox, Field } from './pageBits'
import { instanceLabel, useTarget, type Health, type Instance } from '../lib/target'

type Row = Instance & { status: Health; account: string; connection: string; member: string; role: string; hcmp: string }
interface NodeInfo { id: string; mirrorMemberName: string; mirrorRole: string; state: string }
const emptyEdit = { hostname: '', webServerPort: '', useHttps: false, sslConfig: '', username: '', password: '' }

/// Edit one instance's connection record (PUT /nodes/:id). The password is write-only: blank keeps the stored one.
function EditConnection({ instance, onClose, onDone }: { instance: Instance; onClose: () => void; onDone: () => void }) {
  const [v, setV] = useState<Record<string, string | boolean>>(emptyEdit)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    apiFetch<Record<string, unknown>>(`/nodes/${encodeURIComponent(instance.id)}`)
      .then((n) => setV({ hostname: String(n.hostname ?? ''), webServerPort: String(n.webServerPort ?? ''), useHttps: !!Number(n.useHttps), sslConfig: String(n.sslConfig ?? ''), username: String(n.username ?? ''), password: '' }))
      .catch((e: Error) => setError(e.message))
  }, [instance.id])
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    try {
      await apiFetch(`/nodes/${encodeURIComponent(instance.id)}`, { method: 'PUT', body: JSON.stringify(v) })
      onDone()
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
      setBusy(false)
    }
  }
  const text = (k: string, label: string, type = 'text') => (
    <Field label={label} id={`ec-${k}`}>
      <input id={`ec-${k}`} className="input" type={type} autoComplete={type === 'password' ? 'new-password' : 'off'} value={String(v[k])} onChange={(e) => setV({ ...v, [k]: e.target.value })} />
    </Field>
  )
  return (
    <Modal title={`Edit connection: ${instanceLabel(instance)}`} onClose={onClose}>
      <form onSubmit={submit} style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
        <ErrorBox text={error} />
        {text('hostname', 'Host (Web Gateway)')}
        {text('webServerPort', 'Web Gateway port', 'number')}
        <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 13 }}>
          <input type="checkbox" checked={!!v.useHttps} onChange={(e) => setV({ ...v, useHttps: e.target.checked })} /> Use HTTPS
        </label>
        <Field label="Client SSL/TLS configuration (for HTTPS)" id="ec-sslConfig">
          <RefInput id="ec-sslConfig" kind="sslConfig" local value={String(v.sslConfig)} onChange={(x) => setV({ ...v, sslConfig: x })} />
        </Field>
        {text('username', 'IRIS username')}
        {text('password', 'IRIS password (leave blank to keep the stored one)', 'password')}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button type="button" className="btn" onClick={onClose}>Cancel</button>
          <button type="submit" className="btn btn-primary" disabled={busy}>{busy ? 'Saving…' : 'Save'}</button>
        </div>
      </form>
    </Modal>
  )
}

const STATUS: Record<Health, [Tone, string]> = {
  ok: ['success', 'Connected'],
  auth: ['warning', 'Sign-in needed'],
  missing: ['danger', 'HCMP not installed'],
  down: ['danger', 'Unreachable'],
  checking: ['neutral', 'Checking…'],
}

/// HCMP > Instances: every other instance managed from here, in one table (the rail tiles have the same actions).
export function InstancesPage() {
  const { instances, health, localMe } = useTarget()
  const { credentials } = useAuth()
  const { items, dialogs, setUpServiceFor } = useInstanceActions()
  const [adding, setAdding] = useState(false)
  const [editing, setEditing] = useState<Instance | null>(null)
  const [nodes, setNodes] = useState<Record<string, NodeInfo>>({})
  const loadNodes = useCallback(() => {
    apiFetch<NodeInfo[]>('/nodes').then((l) => setNodes(Object.fromEntries(l.map((n) => [n.id, n])))).catch(() => setNodes({}))
  }, [])
  useEffect(loadNodes, [loadNodes, instances])
  const test = async (i: Instance) => {
    try {
      const r = await apiFetch<{ ok: boolean; error?: string; mirrorRole?: string }>(`/nodes/${encodeURIComponent(i.id)}/test`, { method: 'POST' })
      notify(r.ok ? `HCMP answers on ${i.hostname}${r.mirrorRole ? `, role ${r.mirrorRole}` : ''}.` : `Connection failed: ${r.error}`, 'Test connection', r.ok ? 'info' : 'error')
    } catch (e) {
      notifyError(e, 'Test connection')
    }
    loadNodes()
  }
  const canAdd = can(localMe, 'HCMP_Mirror')
  return (
    <>
      <PageHeader
        breadcrumb="HCMP / Instances"
        title="Instances"
        description="Other IRIS instances you manage from here. Each call runs there as the account shown; an instance is added only if HCMP answers on it."
        actions={
          <span style={{ display: 'inline-flex', gap: 8, flexWrap: 'wrap' }}>
          {setUpServiceFor && instances.length > 0 && (
            <button className="btn" onClick={() => setUpServiceFor(instances)} title="HCMP_Service (%All) on every instance, for config sync and mirror copy">
              Set up service accounts
            </button>
          )}
          <button className="btn btn-primary" disabled={!canAdd} title={canAdd ? undefined : 'Requires HCMP_Mirror'} onClick={() => setAdding(true)}>
            Add instance
          </button>
          </span>
        }
      />
      <DataTable<Row>
        rows={instances.map((i) => ({
          ...i,
          status: health[i.id] ?? 'checking',
          account: remoteUser(i.id) ? `${remoteUser(i.id)} (instance login)` : `${credentials?.username ?? ''} (your login)`,
          connection: i.useHttps ? 'https' : 'http',
          member: nodes[i.id]?.mirrorMemberName ?? '',
          role: nodes[i.id]?.mirrorRole ?? '',
          hcmp: nodes[i.id]?.state ?? '',
        }))}
        rowKey={(i) => i.id}
        columns={[
          { key: 'displayName', label: 'Instance', primary: true, render: (i) => <strong>{instanceLabel(i)}</strong>, text: (i) => instanceLabel(i) },
          { key: 'hostname', label: 'Address', mono: true, text: (i) => `${i.hostname}:${i.webServerPort}` },
          {
            key: 'status',
            label: 'Status',
            render: (i) => <StatusPill tone={STATUS[i.status][0]}>{STATUS[i.status][1]}</StatusPill>,
            text: (i) => STATUS[i.status][1],
          },
          { key: 'member', label: 'Member' },
          { key: 'role', label: 'Role' },
          { key: 'hcmp', label: 'HCMP state' },
          {
            key: 'account',
            label: 'Account used',
          },
          {
            key: 'connection',
            label: 'Connection',
            render: (i) => (i.useHttps ? 'https' : <span style={{ color: 'var(--warning)' }}>http - password in clear</span>),
          },
        ]}
        renderActions={(i) => <RowMenu label={`Actions for ${instanceLabel(i)}`}>{items(i)}
            {nodes[i.id] && (
              <>
                <button role="menuitem" disabled={!canAdd} title={canAdd ? undefined : 'Requires HCMP_Mirror'} onClick={() => setEditing(i)}>Edit connection…</button>
                <button role="menuitem" disabled={!canAdd} title={canAdd ? undefined : 'Requires HCMP_Mirror'} onClick={() => test(i)}>Test connection</button>
              </>
            )}
          </RowMenu>}
      />
      {instances.length === 0 && <p style={{ margin: 0, color: 'var(--text-dim)' }}>No other instance yet: add one, or join this instance to a mirror (members are added automatically).</p>}
      {adding && <AddInstance onClose={() => setAdding(false)} />}
      {editing && <EditConnection instance={editing} onClose={() => setEditing(null)} onDone={() => { setEditing(null); loadNodes() }} />}
      {dialogs}
    </>
  )
}
