import { useState } from 'react'
import { AddInstance } from '../components/AddInstance'
import { DataTable } from '../components/DataTable'
import { useInstanceActions } from '../components/InstanceAccess'
import { PageHeader, RowMenu, StatusPill, type Tone } from '../components/ui'
import { remoteUser } from '../lib/apiClient'
import { useAuth } from '../lib/auth'
import { can } from '../lib/authzGate'
import { instanceLabel, useTarget, type Health, type Instance } from '../lib/target'

type Row = Instance & { status: Health; account: string; connection: string }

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
        renderActions={(i) => <RowMenu label={`Actions for ${instanceLabel(i)}`}>{items(i)}</RowMenu>}
      />
      {instances.length === 0 && <p style={{ margin: 0, color: 'var(--text-dim)' }}>No other instance yet: add one, or join this instance to a mirror (members are added automatically).</p>}
      {adding && <AddInstance onClose={() => setAdding(false)} />}
      {dialogs}
    </>
  )
}
