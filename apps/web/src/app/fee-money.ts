export function parsePaise(value: string): number | null {
  const amount = value.trim();
  if (!/^\d{1,12}(?:\.\d{1,2})?$/.test(amount)) return null;
  const [rupees, fraction = ""] = amount.split(".");
  const paise = Number(rupees) * 100 + Number(fraction.padEnd(2, "0"));
  return paise > 0 ? paise : null;
}

export function formatPaise(value: string) {
  const amount = BigInt(value);
  return `₹${(amount / BigInt(100)).toLocaleString("en-IN")}.${String(amount % BigInt(100)).padStart(2, "0")}`;
}
