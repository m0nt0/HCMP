import { useEffect, useState, type FormEvent } from 'react'
import { InfoIcon } from '../components/icons'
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
/// (IMPHC.Portal.SQL.Execute) — arbitrary statement, any namespace, run as the logged-in user.
/// "Show Plan" uses the same engine the real Management Portal's SQL tool does under the hood
/// (%SQL.Manager.ShowPlan, confirmed live to be built on $SYSTEM.SQL.Explain()) — cost, which
/// index/map gets read, and the execution strategy, as plain text.
export function SqlPage() {
  const lockOperate = useLock('IMPHC_Operate')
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

  return (
    <>
      <div>
        <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Explorer / SQL</div>
        <h1 style={{ fontSize: 24 }}>SQL</h1>
        <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>
          Runs any SQL statement in the given namespace as the logged-in user. Results capped at 200 rows.
        </p>
      </div>

      <form onSubmit={run} className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 12 }}>
        <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end' }}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 5, width: 200 }}>
            <label htmlFor="ns" style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
              Namespace
            </label>
            <select id="ns" value={namespace} onChange={(e) => setNamespace(e.target.value)} style={inputStyle} className="mono">
              {namespaces.map((n) => (
                <option key={n} value={n}>
                  {n}
                </option>
              ))}
            </select>
          </div>
          <button type="submit" className="btn btn-primary" disabled={busy !== null} {...lockOperate}>
            {busy === 'run' ? 'Running…' : 'Run'}
          </button>
          <button type="button" className="btn" disabled={busy !== null} onClick={showPlan} {...lockOperate}>
            {busy === 'plan' ? 'Explaining…' : 'Show Plan'}
          </button>
        </div>
        <textarea
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          rows={5}
          className="mono"
          style={{ ...inputStyle, resize: 'vertical' }}
        />
      </form>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span className="mono">{error}</span>
        </div>
      )}

      {plan && (
        <div className="card" style={{ padding: 18 }}>
          <div style={{ fontSize: 13.5, fontWeight: 500, marginBottom: 14 }}>Query Plan</div>
          <PlanView plan={plan} />
        </div>
      )}

      {result && (
        <div className="card" style={{ padding: 0, overflow: 'auto' }}>
          <table>
            <thead>
              <tr>
                {result.columns.map((c) => (
                  <th key={c}>{c}</th>
                ))}
              </tr>
            </thead>
            <tbody>
              {result.rows.map((row, i) => (
                <tr key={i}>
                  {row.map((cell, j) => (
                    <td key={j} className="mono">
                      {cell === null || cell === undefined || cell === '' ? '—' : String(cell)}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
          <div style={{ padding: '10px 14px', fontSize: 12, color: 'var(--text-faint)', borderTop: '0.5px solid var(--border)' }}>
            {result.rowCount} row{result.rowCount === 1 ? '' : 's'}
          </div>
        </div>
      )}
    </>
  )
}

const inputStyle = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
  width: '100%',
}
