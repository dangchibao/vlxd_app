export function listRefundVouchers(audit, orderId) {
  const voids = new Map();
  for (const entry of audit) {
    if (entry.target === orderId && typeof entry.voidRefundVoucher === 'string') {
      voids.set(entry.voidRefundVoucher, entry);
    }
  }
  return audit
    .filter(entry => entry.target === orderId && entry.id.startsWith('PC-') &&
      Number.isSafeInteger(entry.refundVoucher?.amount) && entry.refundVoucher.amount > 0 &&
      typeof entry.refundVoucher.date === 'string')
    .map(entry => ({
      ...entry.refundVoucher,
      id: entry.id,
      actor: entry.actor,
      reason: entry.detail,
      voided: voids.has(entry.id),
      voidReason: voids.get(entry.id)?.detail,
    }))
    .sort((a, b) => b.date.localeCompare(a.date) || b.id.localeCompare(a.id));
}
