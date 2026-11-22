import { useState, type ReactNode } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { useAuth } from '../lib/auth'
import { useMe } from '../lib/authz'
import { can, requiresText, type Permission } from '../lib/authzGate'
import { useLicense } from '../lib/license'
import { isEnabled, type FeatureName } from '../lib/licenseGate'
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
  needs?: Permission // IMPHC resource (GET /me) needed to open the page; default IMPHC_View. Missing = disabled + "Requires <resource>" tooltip
}

/// The leaf that owns a route, for AppShell's route guard.
export const leafForPath = (path: string) => groups.flatMap((g) => g.leaves).find((l) => l.to === path)

interface Group {
  key: string
  label: string
  icon: ReactNode
  defaultOpen: boolean
  leaves: Leaf[]
}

/// Exported so TopBar's search box can flatten it into a jump-to-page index — one source of truth
/// for "what pages exist" instead of a second hand-maintained list.
export const groups: Group[] = [
  {
    key: 'ops',
    label: 'System Operations',
    icon: <ConsoleIcon />,
    defaultOpen: false,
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
    defaultOpen: false,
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
    defaultOpen: true,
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
    defaultOpen: true,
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
    defaultOpen: false,
    leaves: [{ label: 'Servers', to: '/servers' }],
  },
  {
    key: 'mirror',
    label: 'Mirror',
    icon: <MirrorIcon />,
    defaultOpen: true,
    leaves: [
      { label: 'Status', to: '/mirror', requires: 'mirror' },
      { label: 'Monitor', to: '/mirror/monitor', requires: 'mirror' },
      { label: 'Setup', to: '/mirror/setup', requires: 'mirror' },
      { label: 'Nodes', to: '/mirror/nodes', requires: 'mirror', needs: 'IMPHC_Mirror' }, // M4
      { label: 'Config Sync', to: '/mirror/sync', requires: 'mirror', needs: 'IMPHC_Mirror' },
      { label: 'Install on node', to: '/mirror/install', requires: 'mirror', needs: 'IMPHC_Mirror' },
    ],
  },
  // M15 unblocked parity
  {
    key: 'm15',
    label: 'Encryption & Integration',
    icon: <ShieldIcon />,
    defaultOpen: false,
    leaves: [
      { label: 'Encryption', to: '/encryption', needs: 'IMPHC_Security' },
      { label: 'Managed File Transfer', to: '/mft-connections' },
      { label: 'IntegratedML Configurations', to: '/ml-configs', requires: 'integratedML' },
      { label: 'xDBC Error Log', to: '/xdbc-errors' },
    ],
  },
  {
    key: 'imphc',
    label: 'IMPHC',
    icon: <WrenchIcon />,
    defaultOpen: false,
    leaves: [{ label: 'Settings' }, { label: 'Audit Log' }],
  },
]

export function Sidebar() {
  const location = useLocation()
  const { credentials, logout } = useAuth()
  const license = useLicense()
  const me = useMe()
  const [open, setOpen] = useState<Record<string, boolean>>(() =>
    Object.fromEntries(groups.map((g) => [g.key, g.defaultOpen])),
  )

  const toggle = (key: string) => setOpen((o) => ({ ...o, [key]: !o[key] }))

  return (
    <div className="sidebar">
      <div className="sidebar-brand">
        <div className="cardicon" style={{ background: 'none' }}>
          <img src={`${import.meta.env.BASE_URL}logo-mark.png`} alt="" width={26} height={26} style={{ borderRadius: 7 }} />
        </div>
        <div>
          <div className="sidebar-brand-name">IMPHC</div>
          <div className="sidebar-brand-tag">HardCore Management Portal</div>
        </div>
      </div>

      <Link to="/" className={`navlink-top${location.pathname === '/' ? ' active' : ''}`}>
        <HomeIcon />
        <span>Home</span>
      </Link>

      {groups.map((group) => (
        <div key={group.key}>
          <button
            className="groupbtn"
            onClick={() => toggle(group.key)}
            aria-expanded={open[group.key]}
          >
            {group.icon}
            <span className="grouplabel">{group.label}</span>
            <ChevronIcon style={{ transform: open[group.key] ? 'rotate(90deg)' : 'rotate(0deg)' }} />
          </button>
          {open[group.key] &&
            group.leaves.map((leaf) =>
              leaf.to && !can(me, leaf.needs ?? 'IMPHC_View') ? (
                <span
                  key={leaf.label}
                  className="navleaf disabled"
                  tabIndex={0}
                  aria-disabled="true"
                  title={requiresText(leaf.needs ?? 'IMPHC_View')}
                  aria-description={requiresText(leaf.needs ?? 'IMPHC_View')}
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
                  title={`Non incluso nella licenza: ${leaf.requires}`}
                  aria-description={`Non incluso nella licenza: ${leaf.requires}`}
                >
                  {leaf.label}
                </span>
              ) : leaf.to ? (
                <Link
                  key={leaf.label}
                  to={leaf.to}
                  className={`navleaf${location.pathname === leaf.to ? ' active' : ''}`}
                >
                  {leaf.label}
                </Link>
              ) : (
                <div key={leaf.label} className="navleaf">
                  {leaf.label}
                </div>
              ),
            )}
        </div>
      ))}

      <div style={{ flex: 1 }} />
      <div className="sidebar-footer">
        <div className="avatar">{initials(credentials?.username)}</div>
        <div style={{ display: 'flex', flexDirection: 'column', flex: 1, minWidth: 0 }}>
          <span style={{ fontSize: 12.5, fontWeight: 500, overflow: 'hidden', textOverflow: 'ellipsis' }}>
            {credentials?.username}
          </span>
          <button
            onClick={logout}
            style={{ background: 'none', border: 'none', padding: 0, font: 'inherit', fontSize: 11, color: 'var(--text-faint)', cursor: 'pointer', textAlign: 'left' }}
          >
            Sign out
          </button>
        </div>
      </div>
    </div>
  )
}

function initials(username?: string): string {
  if (!username) return '?'
  return username.slice(0, 2).toUpperCase()
}
