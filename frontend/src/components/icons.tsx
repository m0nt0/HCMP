// Hand-drawn stroke icon set ported from the UI mockup (no icon library — see
// https://claude.ai/artifact/6KiDK5AxgENBJLiWuHKD5z). Kept as plain inline SVG components.
import type { SVGProps } from 'react'

type IconProps = SVGProps<SVGSVGElement>

const base = (props: IconProps) => ({
  width: 15,
  height: 15,
  viewBox: '0 0 24 24',
  fill: 'none',
  stroke: 'currentColor',
  strokeWidth: 1.8,
  className: 'icon',
  ...props,
})

export const HomeIcon = (props: IconProps) => (
  <svg {...base(props)}>
    <path d="M4 11.5 12 5l8 6.5" />
    <path d="M6 10v9h5v-5h2v5h5v-9" />
  </svg>
)

export const ConsoleIcon = (props: IconProps) => (
  <svg {...base(props)}>
    <rect x="3" y="4.5" width="18" height="13" rx="2" />
    <path d="M3 9h18" />
  </svg>
)

export const BracketsIcon = (props: IconProps) => (
  <svg {...base(props)}>
    <path d="M9 6l-6 6 6 6" />
    <path d="M15 6l6 6-6 6" />
  </svg>
)

export const ShieldIcon = (props: IconProps) => (
  <svg {...base(props)}>
    <path d="M12 3l7 3v5c0 4.8-3.1 7.9-7 9-3.9-1.1-7-4.2-7-9V6l7-3z" />
  </svg>
)

export const GearIcon = (props: IconProps) => (
  <svg {...base(props)}>
    <circle cx="12" cy="12" r="3" />
    <path d="M12 2.5v3M12 18.5v3M3.8 6.3l2.2 2M18 15.7l2.2 2M2.5 12h3M18.5 12h3M4 17.7l2.1-2.1M17.9 8.4l2.1-2.1" />
  </svg>
)

export const MirrorIcon = (props: IconProps) => (
  <svg {...base(props)}>
    <circle cx="9" cy="12" r="5.5" />
    <circle cx="15" cy="12" r="5.5" />
  </svg>
)

export const WrenchIcon = (props: IconProps) => (
  <svg {...base(props)}>
    <path d="M14.5 6a3.8 3.8 0 00-5 5L4 16.5 7.5 20 13 14.5a3.8 3.8 0 005-5l-2.4 2.4-2-2 2.4-2.4z" />
  </svg>
)

export const ChevronIcon = (props: IconProps) => (
  <svg {...base({ width: 12, height: 12, strokeWidth: 2, ...props })}>
    <path d="M9 6l6 6-6 6" />
  </svg>
)

export const SearchIcon = (props: IconProps) => (
  <svg {...base({ width: 13, height: 13, strokeWidth: 2, ...props })}>
    <circle cx="10.5" cy="10.5" r="6.5" />
    <path d="M20 20l-4.5-4.5" />
  </svg>
)

export const SunIcon = (props: IconProps) => (
  <svg {...base({ width: 14, height: 14, strokeWidth: 2, ...props })}>
    <circle cx="12" cy="12" r="4" />
    <path d="M12 2v2M12 20v2M4.2 4.2l1.4 1.4M18.4 18.4l1.4 1.4M2 12h2M20 12h2M4.2 19.8l1.4-1.4M18.4 5.6l1.4-1.4" />
  </svg>
)

export const MoonIcon = (props: IconProps) => (
  <svg {...base({ width: 14, height: 14, strokeWidth: 2, ...props })}>
    <path d="M20 14.5A8.5 8.5 0 019.5 4a8.5 8.5 0 1010.5 10.5z" />
  </svg>
)

export const InfoIcon = (props: IconProps) => (
  <svg {...base({ width: 14, height: 14, strokeWidth: 2, ...props })}>
    <circle cx="12" cy="12" r="9" />
    <path d="M12 11v5" />
    <circle cx="12" cy="8" r="0.6" fill="currentColor" stroke="none" />
  </svg>
)

export const IndexIcon = (props: IconProps) => (
  <svg {...base({ width: 13, height: 13, strokeWidth: 1.8, ...props })}>
    <ellipse cx="12" cy="6" rx="7" ry="2.5" />
    <path d="M5 6v6c0 1.4 3.1 2.5 7 2.5s7-1.1 7-2.5V6" />
    <path d="M5 12v6c0 1.4 3.1 2.5 7 2.5s7-1.1 7-2.5v-6" />
  </svg>
)

export const MenuIcon = (props: IconProps) => (
  <svg {...base({ width: 22, height: 22, ...props })}>
    <path d="M4 7h16M4 12h16M4 17h16" />
  </svg>
)
