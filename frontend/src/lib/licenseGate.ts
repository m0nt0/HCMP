/// Pure license-gating helpers (no React) so they are unit-testable: scripts/license-gate.test.mjs.
/// FeatureName mirrors the keys of GET /license/features -> %ZHCMP.Portal.Licensing.Features().
export type FeatureName =
  | 'mirror' | 'ecp' | 'interoperability' | 'analytics' | 'healthShare'
  | 'sharding' | 'integratedML' | 'fhir' | 'columnar' | 'vectorSearch'

export interface LicenseInfo {
  community: boolean
  product: string
  capacity: string
  status: string
  valid: boolean
  expirationDate: string // ISO yyyy-mm-dd, '' when unknown
  features: Record<FeatureName, boolean>
  /// The HSLIB namespace exists (GET /license/features -> hslib). The Health/FHIR pages need `fhir` AND this, the HealthShare registry pages
  /// `healthShare` AND this (never one for the other: Enterprise has fhir only, Community healthShare only).
  hslib?: boolean
}

/// Until the license is loaded (or if the fetch failed) everything is enabled: the backend still
/// enforces the license, and a flash of greyed-out menu on every login would be worse.
export function isEnabled(license: LicenseInfo | null, requires?: FeatureName): boolean {
  if ((requires === 'fhir' || requires === 'healthShare') && license?.hslib === false) return false
  return !requires || !license || license.features[requires] === true
}

export function daysToExpiry(license: LicenseInfo | null, now = new Date()): number | null {
  if (!license?.expirationDate) return null
  return Math.ceil((Date.parse(license.expirationDate + 'T23:59:59') - now.getTime()) / 86_400_000)
}

export const EXPIRY_WARN_DAYS = 30
