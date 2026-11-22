export const errText = (e: unknown) => (e instanceof Error ? e.message : String(e))

/// IRIS booleans arrive as 1/0, "1"/"0", "Yes"/"No" or true/false.
export const isYes = (v: unknown) => v === true || ['1', 'yes', 'true'].includes(String(v).toLowerCase())

/// .input forces the sans font; code-like inputs (SQL, identifiers) opt back into mono.
export const MONO = { fontFamily: 'var(--mono)' } as const
