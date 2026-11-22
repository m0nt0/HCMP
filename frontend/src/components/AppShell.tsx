import type { ReactNode } from 'react'
import { useLocation } from 'react-router-dom'
import { useLicense } from '../lib/license'
import { isEnabled } from '../lib/licenseGate'
import { InfoIcon } from './icons'
import { leafForPath, Sidebar } from './Sidebar'
import { TopBar } from './TopBar'
import './layout.css'

export function AppShell({ children }: { children: ReactNode }) {
  const license = useLicense()
  const { pathname } = useLocation()
  const required = leafForPath(pathname)?.requires // route guard driven by the same nav map as the sidebar
  return (
    <div className="app-shell">
      <Sidebar />
      <div className="main-column">
        <TopBar />
        <div className="content">
          {isEnabled(license, required) ? (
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
