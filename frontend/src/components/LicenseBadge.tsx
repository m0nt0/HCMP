import { Link } from 'react-router-dom'
import { useLicense } from '../lib/license'
import { daysToExpiry, EXPIRY_WARN_DAYS } from '../lib/licenseGate'

/// License chip: neutral normally, amber within EXPIRY_WARN_DAYS of expiry (or not valid), red only once
/// expired. Always a link to the Licensing page.
export function LicenseBadge({ className = '' }: { className?: string }) {
  const license = useLicense()
  if (!license) return null
  const days = daysToExpiry(license)
  let tone = ''
  let text = license.community ? 'Community' : license.product
  if (days !== null && days < 0) {
    tone = ' pill-danger'
    text = 'License expired'
  } else if (!license.valid) {
    tone = ' pill-warning'
    text = 'License not valid'
  } else if (days !== null && days <= EXPIRY_WARN_DAYS) {
    tone = ' pill-warning'
    text = days === 0 ? 'License expires today' : `License expires in ${days} ${days === 1 ? 'day' : 'days'}`
  }
  const title = [license.capacity, license.expirationDate && `Expires ${license.expirationDate}`].filter(Boolean).join(' · ')
  return (
    <Link to="/licensing" className={`pill${tone} ${className}`} title={title}>
      {tone && <span className="dot" aria-hidden="true" />}
      {text}
    </Link>
  )
}
