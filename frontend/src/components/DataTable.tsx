import { useMemo, useState, type ReactNode } from 'react'
import { useNarrow } from '../lib/useNarrow'
import { ChevronIcon } from './icons'
import { SystemTag } from './ui'

export interface Column<T> {
  key: keyof T
  label: string
  /// Identifiers: mono font, never wrapped.
  mono?: boolean
  /// Custom cell (chips, status pill, relative time...). Filtering/sorting still use the raw value, or `text`.
  render?: (row: T) => ReactNode
  /// Plain text used for filter/sort/tooltip when it differs from the raw value (e.g. "Yes" -> "Enabled").
  text?: (row: T) => string
  /// Card title on narrow screens (and where the "system" tag goes). Defaults to the first column.
  primary?: boolean
}

/// Every table in the app goes through this component, so the quick filter, per-column filters and
/// click-to-sort headers apply everywhere automatically. Filtering/sorting is client-side — every
/// list endpoint already returns its full dataset (no pagination). Under 900px the table becomes a
/// list of cards (primary column as the title, the other columns as label/value).
export function DataTable<T extends object>({
  columns,
  rows,
  rowKey,
  renderActions,
  isProtected,
}: {
  columns: Column<T>[]
  rows: T[]
  rowKey: (row: T) => string
  /// Row actions: normally a <RowMenu> (the ⋯ button).
  renderActions?: (row: T) => ReactNode
  /// Rows for which this is true get a small "system" tag after the primary column.
  isProtected?: (row: T) => boolean
}) {
  const [quick, setQuick] = useState('')
  const [colFilters, setColFilters] = useState(false)
  const [filters, setFilters] = useState<Partial<Record<keyof T, string>>>({})
  const [sort, setSort] = useState<{ key: keyof T; dir: 'asc' | 'desc' } | null>(null)
  const narrow = useNarrow()
  const primary = columns.find((c) => c.primary) ?? columns[0]

  const visible = useMemo(() => {
    let result = rows
    const q = quick.trim().toLowerCase()
    if (q) result = result.filter((row) => columns.some((c) => getText(row, c).toLowerCase().includes(q)))
    const activeFilters = Object.entries(filters).filter(([, v]) => Boolean(v)) as [keyof T, string][]
    if (activeFilters.length > 0) {
      result = result.filter((row) =>
        activeFilters.every(([key, value]) => getText(row, columns.find((c) => c.key === key)!).toLowerCase().includes(value.toLowerCase())),
      )
    }
    if (sort) {
      const col = columns.find((c) => c.key === sort.key)!
      result = [...result].sort((a, b) => {
        const cmp = compareValues(a[sort.key], b[sort.key], getText(a, col), getText(b, col))
        return sort.dir === 'asc' ? cmp : -cmp
      })
    }
    return result
  }, [rows, columns, quick, filters, sort])

  const toggleSort = (key: keyof T) => {
    setSort((s) => {
      if (!s || s.key !== key) return { key, dir: 'asc' }
      if (s.dir === 'asc') return { key, dir: 'desc' }
      return null
    })
  }

  const cell = (row: T, c: Column<T>) => {
    if (c.render) return c.render(row)
    const text = getText(row, c)
    return (
      <div className="cell-trunc" title={text}>
        {text}
      </div>
    )
  }

  return (
    <>
      <div className="table-tools">
        <input
          className="input"
          style={{ flex: '1 1 240px', maxWidth: 420 }}
          type="search"
          aria-label="Filter rows"
          placeholder="Filter…"
          value={quick}
          onChange={(e) => setQuick(e.target.value)}
        />
        {!narrow && (
          <button className="btn btn-ghost" aria-pressed={colFilters} onClick={() => setColFilters((v) => !v)}>
            Column filters
          </button>
        )}
        {(quick || rows.length !== visible.length) && (
          <span className="dim" style={{ fontSize: 13 }}>
            {visible.length} of {rows.length}
          </span>
        )}
      </div>

      {narrow ? (
        <div className="rowcards">
          {visible.map((row) => (
            <div key={rowKey(row)} className="card rowcard">
              <div className="rowcard-head">
                <span className={primary.mono ? 'mono' : undefined} style={{ fontWeight: 500, minWidth: 0, overflowWrap: 'anywhere' }}>
                  {primary.render ? primary.render(row) : getText(row, primary)}
                  {isProtected?.(row) && <SystemTag />}
                </span>
                {renderActions?.(row)}
              </div>
              <dl>
                {columns
                  .filter((c) => c !== primary)
                  .map((c) => (
                    <div key={String(c.key)} style={{ display: 'contents' }}>
                      <dt>{c.label}</dt>
                      <dd className={c.mono ? 'mono' : undefined}>{c.render ? c.render(row) : getText(row, c)}</dd>
                    </div>
                  ))}
              </dl>
            </div>
          ))}
        </div>
      ) : (
        <div className="card" style={{ padding: 0, overflow: 'hidden', flex: '1 1 auto', minHeight: 0 }}>
          <div className="table-scroll">
            <table>
              <thead>
                <tr>
                  {columns.map((c) => (
                    <th key={String(c.key)} aria-sort={sort?.key === c.key ? (sort.dir === 'asc' ? 'ascending' : 'descending') : undefined}>
                      <button className="th-sort" onClick={() => toggleSort(c.key)}>
                        <span>{c.label}</span>
                        {sort?.key === c.key && (
                          <ChevronIcon
                            width={10}
                            height={10}
                            style={{ transform: sort.dir === 'asc' ? 'rotate(-90deg)' : 'rotate(90deg)' }}
                          />
                        )}
                      </button>
                    </th>
                  ))}
                  {renderActions && (
                    <th style={{ width: 56 }}>
                      <span className="sr-only">Actions</span>
                    </th>
                  )}
                </tr>
                {colFilters && (
                  <tr className="tr-filter">
                    {columns.map((c) => (
                      <th key={String(c.key)}>
                        <input
                          className="th-filter"
                          aria-label={`Filter ${c.label}`}
                          placeholder="Filter…"
                          value={filters[c.key] ?? ''}
                          onChange={(e) => setFilters((f) => ({ ...f, [c.key]: e.target.value }))}
                        />
                      </th>
                    ))}
                    {renderActions && <th />}
                  </tr>
                )}
              </thead>
              <tbody>
                {visible.map((row) => (
                  <tr key={rowKey(row)}>
                    {columns.map((c) => (
                      <td key={String(c.key)} className={c.mono ? 'mono' : undefined}>
                        {cell(row, c)}
                        {c === primary && isProtected?.(row) && <SystemTag />}
                      </td>
                    ))}
                    {renderActions && <td style={{ textAlign: 'right', whiteSpace: 'nowrap', padding: '6px 16px' }}>{renderActions(row)}</td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
      {visible.length === 0 && (
        <div style={{ padding: 16, fontSize: 14, color: 'var(--text-dim)' }}>
          {rows.length === 0 ? 'No items.' : 'No items match the current filters.'}
        </div>
      )}
    </>
  )
}

function getText<T>(row: T, c: Column<T>): string {
  return c.text ? c.text(row) : formatValue(row[c.key])
}

function compareValues(a: unknown, b: unknown, as: string, bs: string): number {
  if (typeof a === 'number' && typeof b === 'number') return a - b
  return as.localeCompare(bs, undefined, { numeric: true, sensitivity: 'base' })
}

function formatValue(value: unknown): string {
  if (value === null || value === undefined || value === '') return '—'
  if (typeof value === 'boolean') return value ? 'Yes' : 'No'
  return String(value)
}
