import { useMemo, useState, type ReactNode } from 'react'
import { ChevronIcon } from './icons'

export interface Column<T> {
  key: keyof T
  label: string
  mono?: boolean
}

/// Every table in the app goes through this component, so the per-column filter row and
/// click-to-sort headers here apply everywhere automatically (doc/idea follow-up request:
/// "add all the filters in the tables and the ability to sort by the various fields").
/// Filtering/sorting is client-side — every list endpoint already returns its full dataset
/// (no pagination), so this is just a presentation concern, not a data-fetching one.
export function DataTable<T extends object>({
  columns,
  rows,
  rowKey,
  renderActions,
}: {
  columns: Column<T>[]
  rows: T[]
  rowKey: (row: T) => string
  renderActions?: (row: T) => ReactNode
}) {
  const [filters, setFilters] = useState<Partial<Record<keyof T, string>>>({})
  const [sort, setSort] = useState<{ key: keyof T; dir: 'asc' | 'desc' } | null>(null)

  const visible = useMemo(() => {
    let result = rows
    const activeFilters = Object.entries(filters).filter(([, v]) => Boolean(v)) as [keyof T, string][]
    if (activeFilters.length > 0) {
      result = result.filter((row) => activeFilters.every(([key, value]) => matches(row[key], value)))
    }
    if (sort) {
      result = [...result].sort((a, b) => {
        const cmp = compareValues(a[sort.key], b[sort.key])
        return sort.dir === 'asc' ? cmp : -cmp
      })
    }
    return result
  }, [rows, filters, sort])

  const toggleSort = (key: keyof T) => {
    setSort((s) => {
      if (!s || s.key !== key) return { key, dir: 'asc' }
      if (s.dir === 'asc') return { key, dir: 'desc' }
      return null
    })
  }

  return (
    <div className="card" style={{ padding: 0, overflow: 'hidden', flex: '1 1 auto', minHeight: 0 }}>
      <div className="table-scroll">
      <table>
        <thead>
          <tr>
            {columns.map((c) => (
              <th key={String(c.key)} style={{ borderBottom: 'none', paddingBottom: 4 }}>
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
            {renderActions && <th style={{ borderBottom: 'none' }}></th>}
          </tr>
          <tr>
            {columns.map((c) => (
              <th key={String(c.key)} style={{ padding: '4px 14px 8px' }}>
                <input
                  className="th-filter"
                  placeholder="Filter…"
                  value={filters[c.key] ?? ''}
                  onChange={(e) => setFilters((f) => ({ ...f, [c.key]: e.target.value }))}
                />
              </th>
            ))}
            {renderActions && <th style={{ padding: '4px 14px 8px' }}></th>}
          </tr>
        </thead>
        <tbody>
          {visible.map((row) => (
            <tr key={rowKey(row)}>
              {columns.map((c) => (
                <td key={String(c.key)} className={c.mono ? 'mono' : undefined}>
                  {formatValue(row[c.key])}
                </td>
              ))}
              {renderActions && <td style={{ textAlign: 'right', whiteSpace: 'nowrap' }}>{renderActions(row)}</td>}
            </tr>
          ))}
        </tbody>
      </table>
      </div>
      {visible.length === 0 && (
        <div style={{ padding: 16, fontSize: 13, color: 'var(--text-dim)' }}>
          {rows.length === 0 ? 'No items.' : 'No items match the current filters.'}
        </div>
      )}
    </div>
  )
}

function matches(value: unknown, filter: string): boolean {
  return formatValue(value).toLowerCase().includes(filter.toLowerCase())
}

function compareValues(a: unknown, b: unknown): number {
  if (typeof a === 'number' && typeof b === 'number') return a - b
  const as = formatValue(a)
  const bs = formatValue(b)
  return as.localeCompare(bs, undefined, { numeric: true, sensitivity: 'base' })
}

function formatValue(value: unknown): string {
  if (value === null || value === undefined || value === '') return '—'
  if (typeof value === 'boolean') return value ? 'Yes' : 'No'
  return String(value)
}
