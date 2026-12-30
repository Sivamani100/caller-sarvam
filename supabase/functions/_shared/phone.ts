/**
 * Normalizes Indian and international phone numbers to canonical E.164 format.
 * Examples:
 *  - "9876543210" -> "+919876543210"
 *  - "09876543210" -> "+919876543210"
 *  - "08041234567" -> "+918041234567"
 *  - "919876543210" -> "+919876543210"
 *  - "+91 98765-43210" -> "+919876543210"
 */
export function normalizeIndianPhone(raw?: string | null): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;

  const lower = trimmed.toLowerCase();
  if (
    lower === "unknown" ||
    lower === "anonymous" ||
    lower === "private" ||
    lower === "restricted" ||
    lower === "withheld"
  ) {
    return null;
  }

  const hasPlus = trimmed.startsWith("+");
  const digits = trimmed.replace(/\D/g, "");
  if (digits.length < 7 || digits.length > 15) return null;

  if (hasPlus) {
    return `+${digits}`;
  }

  // 10-digit Indian mobile starting 6-9
  if (digits.length === 10 && /^[6-9]/.test(digits)) {
    return `+91${digits}`;
  }

  // 11-digit Indian number with trunk prefix 0 (e.g. 080..., 098...)
  if (digits.length === 11 && digits.startsWith("0")) {
    return `+91${digits.slice(1)}`;
  }

  // 12-digit Indian number without + (91 + 10 digits)
  if (digits.length === 12 && digits.startsWith("91")) {
    return `+${digits}`;
  }

  // Fallback for other national landline / STD formats in India (e.g. 10-digit STD like 8041234567)
  if (digits.length === 10) {
    return `+91${digits}`;
  }

  return `+${digits}`;
}

export function formatDisplayPhone(e164?: string | null): string {
  if (!e164) return "Unknown caller";
  if (e164.startsWith("+91") && e164.length === 13) {
    const num = e164.slice(3);
    return `+91 ${num.slice(0, 5)} ${num.slice(5)}`;
  }
  return e164;
}
