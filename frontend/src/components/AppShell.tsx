import { useCallback, useRef, useState, type ReactNode } from 'react'
import { useLocation } from 'react-router-dom'
import { useMe } from '../lib/authz'
import { can, requiresText } from '../lib/authzGate'
import { useLicense } from '../lib/license'
import { isEnabled } from '../lib/licenseGate'
import { useAuth } from '../lib/auth'
import { instanceLabel, useTarget } from '../lib/target'
import { InfoIcon } from './icons'
import { InstanceActions } from './InstanceAccess'
import { InstanceRail } from './InstanceRail'
import { remoteUser } from '../lib/apiClient'
import { NoticeHost } from './Notice'
import { leafForPath, Sidebar } from './Sidebar'
import { TopBar } from './TopBar'
import './layout.css'

export function AppShell({ children }: { children: ReactNode }) {
  const license = useLicense()
  const { selected } = useTarget()
  const { credentials } = useAuth()
  const me = useMe()
  const { pathname } = useLocation()
  const leaf = leafForPath(pathname) // route guard driven by the same nav map as the sidebar
  const [drawerAt, setDrawerAt] = useState<string | null>(null) // route the drawer was opened on: navigating closes it
  const drawer = drawerAt === pathname
  const menuBtn = useRef<HTMLButtonElement>(null)
  const closeDrawer = useCallback(() => {
    setDrawerAt(null)
    menuBtn.current?.focus()
  }, [])
  const required = leaf?.requires
  const needs = leaf?.needs ?? (leaf ? 'HCMP_View' : undefined)
  return (
    <div className={`app-shell${selected ? ' remote' : ''}`}>
      <NoticeHost />
      <nav className="instance-column" aria-label="Instances">
        <InstanceRail variant="rail" />
      </nav>
      <Sidebar drawerOpen={drawer} onClose={closeDrawer}>
        <InstanceRail variant="list" />
      </Sidebar>
      {drawer && <button className="drawer-backdrop" aria-label="Close menu" tabIndex={-1} onClick={closeDrawer} />}
      <div className="main-column">
        {selected && (
          <div className="target-banner" role="status">
            <InfoIcon />
            <span>
              Managing <strong>{instanceLabel(selected)}</strong> ({selected.hostname}:{selected.webServerPort}). Everything you do here runs on that instance as{' '}
              <strong>{remoteUser(selected.id) ?? credentials?.username}</strong>.
              {!selected.useHttps && ' Plain http: your password is sent unencrypted on every call.'}
            </span>
            <InstanceActions instance={selected} canRemove={can(me, 'HCMP_Mirror')} />
          </div>
        )}
        <TopBar menuRef={menuBtn} drawerOpen={drawer} onMenu={() => setDrawerAt(pathname)} />
        <div className="content">
          {!can(me, needs) ? (
            <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
              <InfoIcon />
              <span>{requiresText(needs!)}: your account does not hold this HCMP resource.</span>
            </div>
          ) : isEnabled(license, required) ? (
            children
          ) : (
            <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
              <InfoIcon />
              <span>Page not available: not included in your license ({required}).</span>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
