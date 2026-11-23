import { Fragment, useEffect, useRef, useState, type ReactNode } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { useAuth } from '../lib/auth'
import { useMe } from '../lib/authz'
import { can, requiresText, type Permission } from '../lib/authzGate'
import { useLicense } from '../lib/license'
import { isEnabled, type FeatureName } from '../lib/licenseGate'
import { LicenseBadge } from './LicenseBadge'
import {
  BracketsIcon,
  ChevronIcon,
  ConsoleIcon,
  GearIcon,
  HomeIcon,
  MirrorIcon,
  ShieldIcon,
  WrenchIcon,
} from './icons'

export interface Leaf {
  label: string
  to?: string // omitted = not built yet, rendered as inert text (matches the mockup convention)
  requires?: FeatureName // license feature (GET /license/features); unlicensed = disabled + route guarded. Add it here for new entries.
  sub?: string // small sub-heading shown above the first leaf of each run (Interoperability groups its entries)
  needs?: Permission // HCMP resource (GET /me) needed to open the page; default HCMP_View. Missing = disabled + "Requires <resource>" tooltip
}

/// The leaf that owns a route, for AppShell's route guard.
export const leafForPath = (path: string) => groups.flatMap((g) => g.leaves).find((l) => l.to === path)

interface Group {
  key: string
  label: string
  icon: ReactNode
  leaves: Leaf[]
  hideUnlicensed?: boolean // the whole section disappears (not just greyed out) when its leaves' license feature is off
}

/// Exported so TopBar's search box can flatten it into a jump-to-page index — one source of truth
/// for "what pages exist" instead of a second hand-maintained list.
export const groups: Group[] = [
  {
    key: 'ops',
    label: 'System Operations',
    icon: <ConsoleIcon />,
    leaves: [
      { label: 'Processes', to: '/processes' },
      { label: 'Locks', to: '/locks' },
      { label: 'Local Databases', to: '/databases' },
      { label: 'Task Manager', to: '/tasks' },
      { label: 'Background Tasks', to: '/background-tasks' },
      { label: 'Web Sessions', to: '/csp-sessions' },
      { label: 'Licensing', to: '/licensing' },
      { label: 'System Monitor', to: '/monitoring' },
      { label: 'System Logs', to: '/system-logs' },
    ],
  },
  {
    key: 'explorer',
    label: 'System Explorer',
    icon: <BracketsIcon />,
    leaves: [
      { label: 'Classes', to: '/classes' },
      { label: 'Routines', to: '/routines' },
      { label: 'SQL', to: '/sql' },
      { label: 'SQL Activity', to: '/sql-activity' },
      { label: 'Globals', to: '/globals' },
    ],
  },
  {
    key: 'security',
    label: 'Security',
    icon: <ShieldIcon />,
    leaves: [
      { label: 'Users', to: '/users' },
      { label: 'Roles', to: '/roles' },
      { label: 'Resources', to: '/resources' },
      { label: 'Applications', to: '/applications' },
      { label: 'SSL/TLS Configs', to: '/ssl-configs' },
      { label: 'Services', to: '/services' },
      { label: 'System Security Settings', to: '/security-settings' },
      { label: 'Auditing', to: '/auditing' },
      { label: 'Two-Factor Phone Providers', to: '/phone-providers' },
      { label: 'X.509 Credentials', to: '/x509-credentials' },
      { label: 'LDAP', to: '/ldap-configs' },
      { label: 'OAuth 2.0 / OpenID Connect', to: '/oauth2-clients' },
    ],
  },
  {
    key: 'config',
    label: 'Configuration',
    icon: <GearIcon />,
    leaves: [
      { label: 'Namespaces', to: '/namespaces' },
      { label: 'Databases', to: '/databases' },
      { label: 'Mappings', to: '/mappings' },
      { label: 'Memory and Startup', to: '/config/Startup' },
      { label: 'ECP', to: '/config/ECP' },
      { label: 'ECP App/Data Servers', to: '/config-list/ECPServers', requires: 'ecp' },
      { label: 'External Language Servers', to: '/config-list/Gateways' },
      { label: 'Journal', to: '/config/Journal' },
      { label: 'Work Queue Manager', to: '/config-list/WorkQueues' },
      { label: 'Additional Settings: Advanced', to: '/config/Miscellaneous' },
      { label: 'Additional Settings: Cluster', to: '/config/Cluster' },
      { label: 'Additional Settings: Telnet', to: '/config/Telnet' },
      { label: 'Additional Settings: MagTapes', to: '/config-list/MagTapes' },
      { label: 'Additional Settings: Devices', to: '/config-list/Devices' },
      { label: 'National Language Support', to: '/config-list/NLS.Locales' },
      { label: 'Sharding', to: '/sharding', requires: 'sharding' }, // M17
      { label: 'Report Servers', to: '/report-servers' },
    ],
  },
  {
    key: 'connectivity',
    label: 'Connectivity',
    icon: <MirrorIcon />,
    leaves: [{ label: 'Servers', to: '/servers' }],
  },
  {
    key: 'mirror',
    label: 'Mirror',
    icon: <MirrorIcon />,
    leaves: [
      { label: 'Status', to: '/mirror', requires: 'mirror' },
      { label: 'Monitor', to: '/mirror/monitor', requires: 'mirror' },
      { label: 'Setup', to: '/mirror/setup', requires: 'mirror' },
      { label: 'Nodes', to: '/mirror/nodes', requires: 'mirror', needs: 'HCMP_Mirror' }, // M4
      { label: 'Config Sync', to: '/mirror/sync', requires: 'mirror', needs: 'HCMP_Mirror' },
      { label: 'Install on node', to: '/mirror/install', requires: 'mirror', needs: 'HCMP_Mirror' },
    ],
  },
  // M18 phase 1: Interoperability (license feature `interoperability`; the Health/FHIR menu will gate on `fhir` + HSLIB, never healthShare)
  {
    key: 'interop',
    label: 'Interoperability',
    icon: <WrenchIcon />,
    leaves: [
      { label: 'Productions', to: '/interop/productions', requires: 'interoperability', sub: 'Monitor' },
      { label: 'Message Viewer', to: '/interop/messages', requires: 'interoperability', sub: 'Monitor' },
      { label: 'Visual Trace', to: '/interop/trace', requires: 'interoperability', sub: 'Monitor' },
      { label: 'Event Log', to: '/interop/log', requires: 'interoperability', sub: 'Monitor' },
      { label: 'Queues', to: '/interop/queues', requires: 'interoperability', sub: 'Monitor' },
      { label: 'Jobs', to: '/interop/jobs', requires: 'interoperability', sub: 'Monitor' },
      { label: 'Suspended Messages', to: '/interop/suspended', requires: 'interoperability', sub: 'Monitor' },
      { label: 'Worklist', to: '/interop/worklist', requires: 'interoperability', needs: 'HCMP_Operate', sub: 'Monitor' }, // M18 phase 5
      { label: 'Business Rules', to: '/interop/rules', requires: 'interoperability', sub: 'Build' },
      { label: 'Data Transformations', to: '/interop/dtls', requires: 'interoperability', sub: 'Build' },
      { label: 'Business Processes (BPL)', to: '/interop/bpls', requires: 'interoperability', sub: 'Build' },
      { label: 'Record Maps', to: '/interop/recmaps', requires: 'interoperability', sub: 'Build' },
      { label: 'EDI Schemas', to: '/interop/schemas', requires: 'interoperability', sub: 'Build' }, // M18 phase 5
      { label: 'Credentials', to: '/interop/credentials', requires: 'interoperability', needs: 'HCMP_Security', sub: 'Configure' },
      { label: 'Default Settings', to: '/interop/default-settings', requires: 'interoperability', sub: 'Configure' },
      { label: 'Lookup Tables', to: '/interop/lookup', requires: 'interoperability', sub: 'Configure' },
      { label: 'Deployment', to: '/interop/deployment', requires: 'interoperability', needs: 'HCMP_Config', sub: 'Configure' },
      { label: 'DICOM Settings', to: '/interop/dicom', requires: 'interoperability', sub: 'Configure' }, // M18 phase 5
      { label: 'Publish and Subscribe', to: '/interop/pubsub', requires: 'interoperability', sub: 'Configure' },
      { label: 'Workflow', to: '/interop/workflow', requires: 'interoperability', sub: 'Configure' },
      { label: 'Service Registry', to: '/interop/registry', requires: 'interoperability', sub: 'Configure' },
      { label: 'Testing Service', to: '/interop/testing', requires: 'interoperability', sub: 'Tools' },
      { label: 'Purge Data', to: '/interop/purge', requires: 'interoperability', sub: 'Tools' },
    ],
  },
  // M18 phase 6: Health / FHIR. Shown when feature `fhir` is on AND the HSLIB namespace exists (isEnabled('fhir') checks both); never gated on healthShare.
  {
    key: 'health',
    label: 'Health',
    icon: <ShieldIcon />,
    hideUnlicensed: true,
    leaves: [
      { label: 'FHIR Servers', to: '/health/endpoints', requires: 'fhir' },
      { label: 'FHIR Packages', to: '/health/packages', requires: 'fhir' },
      { label: 'Repository Data', to: '/health/data', requires: 'fhir' },
      { label: 'Maintenance', to: '/health/maintenance', requires: 'fhir' },
    ],
  },
  // HCMP's own pages: the audit log of what HCMP changed (HCMP_Security)
  {
    key: 'hcmp',
    label: 'HCMP',
    icon: <ShieldIcon />,
    leaves: [{ label: 'Instances', to: '/instances' }, { label: 'Audit Log', to: '/audit-log', needs: 'HCMP_Security' }],
  },
  // M15 unblocked parity
  {
    key: 'm15',
    label: 'Encryption & Integration',
    icon: <ShieldIcon />,
    leaves: [
      { label: 'Encryption', to: '/encryption', needs: 'HCMP_Security' },
      { label: 'Managed File Transfer', to: '/mft-connections' },
      { label: 'IntegratedML Configurations', to: '/ml-configs', requires: 'integratedML' },
      { label: 'xDBC Error Log', to: '/xdbc-errors' },
    ],
  },
]

/// Only the section that owns the current route is expanded (others show their item count); a click still toggles any section.
export function Sidebar({ drawerOpen, onClose, children }: { drawerOpen: boolean; onClose: () => void; children?: ReactNode }) {
  const { pathname } = useLocation()
  const { credentials, logout } = useAuth()
  const license = useLicense()
  const me = useMe()
  const current = groups.find((g) => g.leaves.some((l) => l.to === pathname))?.key
  // manual toggles are scoped to the route they were made on, so navigating re-derives the expanded section
  const [manual, setManual] = useState<{ path: string; open: Record<string, boolean> }>({ path: pathname, open: {} })
  const root = useRef<HTMLElement>(null)
  useEffect(() => {
    if (!drawerOpen) return
    root.current?.querySelector<HTMLElement>('.drawer-close')?.focus() // focus moves into the drawer
    const onKey = (e: globalThis.KeyboardEvent) => e.key === 'Escape' && onClose()
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [drawerOpen, onClose])

  const isOpen = (key: string) => (manual.path === pathname ? manual.open[key] : undefined) ?? key === current
  const toggle = (key: string) => setManual({ path: pathname, open: { ...(manual.path === pathname ? manual.open : {}), [key]: !isOpen(key) } })

  return (
    <nav ref={root} aria-label="Main" className={`sidebar${drawerOpen ? ' open' : ''}`}>
      <div className="sidebar-brand">
        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          <img src={`${import.meta.env.BASE_URL}logo-mark.png`} alt="" width={26} height={26} style={{ borderRadius: 7 }} />
          <div>
            <div className="sidebar-brand-name">HCMP</div>
            <div className="sidebar-brand-tag">HardCore Management Portal</div>
          </div>
        </div>
        <button className="iconbtn drawer-close" onClick={onClose} aria-label="Close menu">
          <span aria-hidden="true" style={{ fontSize: 24, lineHeight: 1 }}>×</span>
        </button>
      </div>

      {children}

      <Link to="/" className={`navlink-top${pathname === '/' ? ' active' : ''}`}>
        <HomeIcon />
        <span>Home</span>
      </Link>

      {groups.filter((g) => !g.hideUnlicensed || isEnabled(license, g.leaves[0]?.requires)).map((group) => (
        <div key={group.key}>
          <button
            className={`groupbtn${group.key === current ? ' current' : ''}`}
            onClick={() => toggle(group.key)}
            aria-expanded={isOpen(group.key)}
          >
            {group.icon}
            <span className="grouplabel">{group.label}</span>
            {!isOpen(group.key) && <span className="groupcount">{group.leaves.length}</span>}
            <ChevronIcon className="icon chev" style={{ transform: isOpen(group.key) ? 'rotate(90deg)' : 'rotate(0deg)' }} />
          </button>
          {isOpen(group.key) &&
            group.leaves.map((leaf, n) => (
              <Fragment key={leaf.label}>
                {leaf.sub && leaf.sub !== group.leaves[n - 1]?.sub && <div className="navsub">{leaf.sub}</div>}
                {leaf.to && !can(me, leaf.needs ?? 'HCMP_View') ? (
                <span
                  key={leaf.label}
                  className="navleaf disabled"
                  tabIndex={0}
                  aria-disabled="true"
                  title={requiresText(leaf.needs ?? 'HCMP_View')}
                  aria-description={requiresText(leaf.needs ?? 'HCMP_View')}
                >
                  {leaf.label}
                </span>
              ) : leaf.to && !isEnabled(license, leaf.requires) ? (
                // span, not Link: not clickable, but tabIndex keeps it keyboard-reachable so the reason can be read
                <span
                  key={leaf.label}
                  className="navleaf disabled"
                  tabIndex={0}
                  aria-disabled="true"
                  title={`Not included in your license: ${leaf.requires}`}
                  aria-description={`Not included in your license: ${leaf.requires}`}
                >
                  {leaf.label}
                </span>
              ) : leaf.to ? (
                <Link
                  key={leaf.label}
                  to={leaf.to}
                  className={`navleaf${pathname === leaf.to ? ' active' : ''}`}
                >
                  {leaf.label}
                </Link>
              ) : (
                <div key={leaf.label} className="navleaf">
                  {leaf.label}
                </div>
              )}
              </Fragment>
            ))}
        </div>
      ))}

      <div style={{ flex: 1 }} />
      <LicenseBadge className="drawer-license" />
      <div className="sidebar-footer">
        <div className="avatar">{initials(credentials?.username)}</div>
        <div style={{ display: 'flex', flexDirection: 'column', flex: 1, minWidth: 0 }}>
          <span style={{ fontSize: 12.5, fontWeight: 500, overflow: 'hidden', textOverflow: 'ellipsis' }}>
            {credentials?.username}
          </span>
          <button className="signout" onClick={logout}>
            Sign out
          </button>
        </div>
      </div>
    </nav>
  )
}

function initials(username?: string): string {
  if (!username) return '?'
  return username.slice(0, 2).toUpperCase()
}
