import { useEffect, useState } from 'react'

const QUERY = '(max-width: 899px)'

/// True under 900px (phone/tablet): tables switch to cards, the sidebar to a drawer (same breakpoint as the CSS).
export function useNarrow(): boolean {
  const [narrow, setNarrow] = useState(() => window.matchMedia(QUERY).matches)
  useEffect(() => {
    const mq = window.matchMedia(QUERY)
    const on = () => setNarrow(mq.matches)
    mq.addEventListener('change', on)
    return () => mq.removeEventListener('change', on)
  }, [])
  return narrow
}
