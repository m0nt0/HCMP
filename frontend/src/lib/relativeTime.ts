/// "3 min ago" / "never" for IRIS timestamps ("2026-11-22 20:56:50.585", server-local, or an ISO
/// date). Pure (no React) so scripts/relative-time.test.mjs can run it. Unparseable input is returned as-is.
export function relativeTime(value: unknown, now = new Date()): string {
  const s = String(value ?? '').trim()
  if (!s) return 'never'
  const t = Date.parse(s.replace(' ', 'T'))
  if (Number.isNaN(t)) return s
  const sec = Math.round((now.getTime() - t) / 1000)
  if (sec < -60) return s.slice(0, 10) // future (clock skew / expiry dates): show the date
  if (sec < 45) return 'just now'
  const min = Math.round(sec / 60)
  if (min < 60) return `${min} min ago`
  const h = Math.round(min / 60)
  if (h < 24) return `${h} h ago`
  const d = Math.round(h / 24)
  if (d < 30) return `${d} ${d === 1 ? 'day' : 'days'} ago`
  return s.slice(0, 10)
}
