import { useEffect, useState, type FormEvent } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader } from '../components/ui'
import { ErrorBox, Field } from './pageBits'
import { MONO } from './pageUtil'
import { PlanView } from '../components/PlanView'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface SqlResult {
  columns: string[]
  rows: unknown[][]
  rowCount: number
}

interface NamespaceRow {
  name: string
}

/// System Explorer / SQL. Same capability as the stock Management Portal's SQL tool
/// (%ZHCMP.Portal.SQL.Execute) — arbitrary statement, any namespace, run as the logged-in user.
/// "Show Plan" uses the same engine the real Management Portal's SQL tool does under the hood
/// (%SQL.Manager.ShowPlan, confirmed live to be built on $SYSTEM.SQL.Explain()) — cost, which
/// index/map gets read, and the execution strategy, as plain text.
export function SqlPage() {
  const lockOperate = useLock('HCMP_Operate')
  const [namespaces, setNamespaces] = useState<string[]>([])
  const [namespace, setNamespace] = useState('%SYS')
  const [query, setQuery] = useState('SELECT TOP 10 Name, Enabled FROM Security.Users')
  const [result, setResult] = useState<SqlResult | null>(null)
  const [plan, setPlan] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState<'run' | 'plan' | null>(null)

  useEffect(() => {
    apiFetch<NamespaceRow[]>('/namespaces')
      .then((rows) => setNamespaces(rows.map((r) => r.name)))
      .catch(() => setNamespaces([]))
  }, [])

  const run = async (e: FormEvent) => {
    e.preventDefault()
    setBusy('run')
    setError(null)
    setPlan(null)
    try {
      const res = await apiFetch<SqlResult | { error: string }>('/sql', {
        method: 'POST',
        body: JSON.stringify({ namespace, query }),
      })
      if ('error' in res) {
        setError(res.error)
        setResult(null)
      } else {
        setResult(res)
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(null)
    }
  }

  const showPlan = async () => {
    setBusy('plan')
    setError(null)
    setResult(null)
    try {
      const res = await apiFetch<{ plan: string } | { error: string }>('/sql/explain', {
        method: 'POST',
        body: JSON.stringify({ namespace, query }),
      })
      if ('error' in res) {
        setError(res.error)
        setPlan(null)
      } else {
        setPlan(res.plan)
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(null)
    }
  }

  const resultRows = result?.rows.map((r, i) => Object.fromEntries([['_i', String(i)], ...r.map((c, j) => [`c${j}`, c === null || c === undefined ? '' : String(c)])])) ?? []

  return (
    <>
      <PageHeader
        breadcrumb="System Explorer / SQL"
        title="SQL"
        description="Run an SQL statement in a namespace as the logged-in user. Results are capped at 200 rows."
      />

      <form onSubmit={run} className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 14 }}>
        <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap' }}>
          <Field label="Namespace" id="ns">
            <select id="ns" value={namespace} onChange={(e) => setNamespace(e.target.value)} className="input mono" style={{ minWidth: 180 }}>
              {namespaces.map((n) => (
                <option key={n} value={n}>
                  {n}
                </option>
              ))}
            </select>
          </Field>
          <button type="submit" className="btn btn-primary" disabled={busy !== null} {...lockOperate}>
            {busy === 'run' ? 'Running…' : 'Run'}
          </button>
          <button type="button" className="btn" disabled={busy !== null} onClick={showPlan} {...lockOperate}>
            {busy === 'plan' ? 'Explaining…' : 'Show plan'}
          </button>
        </div>
        <Field label="Statement" id="sql-query">
          <textarea
            id="sql-query"
            value={query}
            spellCheck={false}
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => {
              if ((e.ctrlKey || e.metaKey) && e.key === 'Enter') run(e)
            }}
            rows={6}
            className="input mono"
            style={{ ...MONO, height: 'auto', padding: 12, resize: 'vertical', lineHeight: 1.5, fontSize: 14 }}
          />
          <span className="dim" style={{ fontSize: 13 }}>Ctrl/Cmd+Enter runs the statement.</span>
        </Field>
      </form>

      <ErrorBox text={error} />

      {plan && (
        <div className="card" style={{ padding: 18 }}>
          <div style={{ fontSize: 16, fontWeight: 500, marginBottom: 14 }}>Query plan</div>
          <PlanView plan={plan} />
        </div>
      )}

      {result && (
        <>
          <div className="dim" role="status" style={{ fontSize: 14 }}>
            {result.rowCount} row{result.rowCount === 1 ? '' : 's'}
          </div>
          {result.columns.length > 0 && (
            <DataTable
              columns={result.columns.map((c, j) => ({ key: `c${j}`, label: c, mono: true, primary: j === 0 }))}
              rows={resultRows}
              rowKey={(r) => r._i}
            />
          )}
        </>
      )}
    </>
  )
}
