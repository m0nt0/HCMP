/// Pure authorization helpers (no React) so they are unit-testable: scripts/authz-gate.test.mjs.
/// Permission = HCMP resource names (%ZHCMP.REST.Authz.Resources); GET /me returns the ones the user holds.
export type Permission = 'HCMP_View' | 'HCMP_Operate' | 'HCMP_Security' | 'HCMP_Config' | 'HCMP_Mirror' | 'HCMP_Messages'

export interface MeInfo {
  username: string
  roles: string[]
  permissions: Permission[]
}

/// Until /me is loaded (or if the fetch failed) everything is enabled: the backend enforces anyway (403),
/// a flash of greyed-out UI on every login would be worse. Same stance as the license gate.
export function can(me: MeInfo | null, needs?: Permission): boolean {
  return !needs || !me || me.permissions.includes(needs)
}

export const requiresText = (needs: Permission) => `Requires ${needs}`

/// Props to spread on a write button: disabled + tooltip when the user lacks the permission, nothing otherwise.
export function lockProps(me: MeInfo | null, needs?: Permission): { disabled?: true; title?: string } {
  return can(me, needs) || !needs ? {} : { disabled: true, title: requiresText(needs) }
}
