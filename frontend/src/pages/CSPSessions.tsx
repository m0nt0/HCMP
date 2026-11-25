import { useEffect, useRef, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RowMenu } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { useAutoRefresh } from '../lib/useAutoRefresh'
import { Confirm, ErrorBox, Loading, type Ask } from './pageBits'

interface CSPSession {
  id: string
  username: string
  preserve: string
  application: string
  timeout: string
  licenseId: string
  sesProcessId: string
  allowEndSession: string
}

/// System Operations → Web Sessions. Backed by %CSP.Session:SessionInfo, same query the real
/// portal's page uses (doc/plan.md M9); End Session calls the same $$DeleteSession^%SYS.cspServer
/// entry point the real portal's button does.
export function CSPSessionsPage() {
  const lockOperate = useLock('HCMP_Operate')
  const [rows, setRows] = useState<CSPSession[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
  const askOpen = useRef(false)
  askOpen.current = !!ask

  const load = () => {
    apiFetch<CSPSession[]>('/csp-sessions')
      .then((r) => {
        setRows(r)
        setError(null)
      })
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])
  useAutoRefresh(load, () => askOpen.current, 10000)

  const end = (row: CSPSession) =>
    setAsk({
      title: 'End this session?',
      body: <>The session of {row.username || 'an unauthenticated user'} in <span className="mono">{row.application || 'unknown application'}</span> is closed and that user has to sign in again.</>,
      label: 'End session',
      run: async () => {
        await apiFetch(`/csp-sessions/${encodeURIComponent(row.id)}`, { method: 'DELETE' })
        load()
      },
    })

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Web Sessions"
        title="Web Sessions"
        description={rows ? `${rows.length} open web sessions, refreshed every 10 seconds. End a session from its row menu.` : 'Open CSP / web application sessions.'}
        actions={
          <button className="btn" onClick={load}>
            Refresh
          </button>
        }
      />
      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            { key: 'id', label: 'Session ID', mono: true },
            { key: 'username', label: 'Username' },
            { key: 'application', label: 'Application', mono: true },
            { key: 'timeout', label: 'Timeout', mono: true },
            { key: 'sesProcessId', label: 'Process', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => r.id}
          renderActions={(row) => (
            <RowMenu label={`Actions for session ${row.id}`}>
              <button role="menuitem" className="menu-danger" disabled={row.allowEndSession === '0'} onClick={() => end(row)} {...lockOperate}>
                End session…
              </button>
            </RowMenu>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}
