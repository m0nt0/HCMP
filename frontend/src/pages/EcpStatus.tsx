import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { StatusPill, type Tone } from '../components/ui'
import { ErrorBox, H2, Loading } from './pageBits'
import { apiFetch } from '../lib/apiClient'

interface Conn {
  name: string
  host?: string
  status: string
  address: string
  port: string
}
interface Status {
  serviceEnabled: boolean
  dataServers: Conn[]
  appServers: Conn[]
}

const tone = (s: string): Tone => (s === 'Normal' ? 'success' : s === 'Trouble' || s === 'Connection Failed' || s === 'Invalid' ? 'danger' : 'warning')
const statusCol = { key: 'status', label: 'Status', render: (r: Conn) => <StatusPill tone={tone(r.status)}>{r.status}</StatusPill>, text: (r: Conn) => r.status } as const

/// Read-only ECP connection status (the stock portal's ECP Settings page): the data servers this instance uses as an
/// application server, and the application servers connected to it as a data server.
export function EcpStatus() {
  const [data, setData] = useState<Status | null>(null)
  const [error, setError] = useState('')
  useEffect(() => {
    apiFetch<Status>('/ecp/status').then(setData, (e: Error) => setError(e.message))
  }, [])
  if (error) return <ErrorBox text={error} />
  if (!data) return <Loading />
  return (
    <>
      <H2>Data servers (this instance is the application server)</H2>
      {data.dataServers.length === 0 ? (
        <p className="dim" style={{ margin: 0 }}>No ECP data servers are defined. Add one under ECP App/Data Servers.</p>
      ) : (
        <DataTable
          columns={[{ key: 'name', label: 'Server', mono: true }, { key: 'host', label: 'Host', mono: true }, statusCol, { key: 'address', label: 'IP address', mono: true }, { key: 'port', label: 'Port', mono: true }]}
          rows={data.dataServers}
          rowKey={(r) => r.name}
        />
      )}
      <H2>Application servers connected to this instance (this instance is the data server)</H2>
      {!data.serviceEnabled && <p className="dim" style={{ margin: 0 }}>The %Service_ECP service is disabled here, so no application server can connect. Enable it under Security / Services.</p>}
      {data.appServers.length === 0 ? (
        <p className="dim" style={{ margin: 0 }}>No application server is connected.</p>
      ) : (
        <DataTable
          columns={[{ key: 'name', label: 'Application server', mono: true }, statusCol, { key: 'address', label: 'IP address', mono: true }, { key: 'port', label: 'Port', mono: true }]}
          rows={data.appServers}
          rowKey={(r) => r.name}
        />
      )}
    </>
  )
}
