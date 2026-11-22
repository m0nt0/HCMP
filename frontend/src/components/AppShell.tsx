import type { ReactNode } from 'react'
import { useLocation } from 'react-router-dom'
import { useMe } from '../lib/authz'
import { can, requiresText } from '../lib/authzGate'
import { useLicense } from '../lib/license'
import { isEnabled } from '../lib/licenseGate'
import { InfoIcon } from './icons'
import { leafForPath, Sidebar } from './Sidebar'
import { TopBar } from './TopBar'
import './layout.css'

export function AppShell({ children }: { children: ReactNode }) {
  const license = useLicense()
  const me = useMe()
  const { pathname } = useLocation()
  const leaf = leafForPath(pathname) // route guard driven by the same nav map as the sidebar
  const required = leaf?.requires
  const needs = leaf?.needs ?? (leaf ? 'IMPHC_View' : undefined)
  return (
    <div className="app-shell">
      <Sidebar />
      <div className="main-column">
        <TopBar />
        <div className="content">
          {!can(me, needs) ? (
            <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
              <InfoIcon />
              <span>{requiresText(needs!)}: your account does not hold this IMPHC resource.</span>
            </div>
          ) : isEnabled(license, required) ? (
            children
          ) : (
            <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
              <InfoIcon />
              <span>Pagina non disponibile: non incluso nella licenza ({required}).</span>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
