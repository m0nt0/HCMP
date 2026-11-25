import { useEffect, useRef } from 'react'

/// Calls `load` every `ms` unless `paused()`; cleared on unmount.
export function useAutoRefresh(load: () => void, paused: () => boolean, ms = 5000) {
  const latest = useRef({ load, paused })
  latest.current = { load, paused }
  useEffect(() => {
    const t = setInterval(() => !latest.current.paused() && latest.current.load(), ms)
    return () => clearInterval(t)
  }, [ms])
}
