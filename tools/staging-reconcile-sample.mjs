import assert from 'node:assert/strict';

export async function runReconciliation({ operations, actor, store, snapshot, listRefundVouchers, allowChanges }) {
  const orderId = 'DEMO-DH-1';
  const customerId = 'DEMO-KH-1';
  const productId = 'DEMO-GACH-1';
  const reason = 'Đối soát chứng từ mẫu trên staging';
  const preview = (type, args) => operations.preview({ store, commands: [{ type, id: orderId, args, reason }] }, actor);
  async function commit(type, args) {
    const plan = await preview(type, args);
    allowChanges(plan);
    const receipt = await operations.apply(plan.id, plan.digest, actor);
    assert.deepEqual(await operations.apply(plan.id, plan.digest, actor), receipt, 'Replay must reuse receipt');
    return snapshot(store);
  }
  function check(snapshot, { total, paid, refund, extra, debt, stock }) {
    const order = snapshot.data.orders.find(row => row.id === orderId);
    assert.equal(order.total, total);
    assert.equal(order.ship, 50000);
    assert.equal(order.payments.filter(row => row.voided !== true).reduce((sum, row) => sum + row.amount, 0), paid);
    assert.equal(order.refund ?? 0, refund);
    assert.equal(Math.max(0, paid - refund - total), extra);
    assert.equal(Math.max(0, total - paid + refund), debt);
    const product = snapshot.data.products.find(row => row.id === productId);
    assert.equal(product.lots[0].area, stock);
    assert.equal(product.lots[0].reserved, 0);
    assert.deepEqual(snapshot.data.requests, [{ id: 'DEMO-REQUEST-1', orderId }]);
  }
  async function checkBook(total, received, debt) {
    const overview = await operations.overview(store, actor);
    assert.equal(overview.books[customerId].receivable, total);
    assert.equal(overview.books[customerId].received, received);
    assert.equal(overview.financials.debt, debt);
  }

  const quantity = store === 'bay-hai' ? 3 : 4;
  const area = quantity * 10000;
  const total = quantity * 100000 + 50000;
  const stock = 720000 + 28800 - area;
  const amending = await commit('order.amend', { lines: [{ productId, area, basePrice: 100000,
    saleUnit: 'm²', saleQuantity: String(quantity) }], ship: 50000, discount: 0 });
  check(amending, { total, paid: 100000, refund: 0, extra: 0, debt: total - 100000, stock });
  await checkBook(total, 100000, total - 100000);

  const paid = total + 62000;
  const collected = await commit('payment.reconcile', { paymentId: 'DEMO-TT-1', amount: paid });
  check(collected, { total, paid, refund: 0, extra: 62000, debt: 0, stock });
  await checkBook(total, total, 0);

  const first = await commit('order.refundIssue', { amount: 20000, refundDate: '2026-01-14', refundMethod: 'Tiền mặt' });
  check(first, { total, paid, refund: 20000, extra: 42000, debt: 0, stock });
  const second = await commit('order.refundIssue', { amount: 50000, refundDate: '2026-01-15', refundMethod: 'Chuyển khoản' });
  check(second, { total, paid, refund: 70000, extra: 0, debt: 8000, stock });
  await checkBook(total, total - 8000, 8000);
  const vouchers = listRefundVouchers(second.data.audit, orderId);
  assert.deepEqual(vouchers.map(({ amount, voided }) => [amount, voided]), [[50000, false], [20000, false]]);
  await assert.rejects(preview('order.refundIssue', { amount: paid, refundDate: '2026-01-16', refundMethod: 'Tiền mặt' }),
    { status: 422 });
  assert.deepEqual(await snapshot(store), second);

  const ended = await commit('order.refundVoid', { voucherId: vouchers[0].id });
  check(ended, { total, paid, refund: 20000, extra: 42000, debt: 0, stock });
  await checkBook(total, total, 0);
  assert.deepEqual(listRefundVouchers(ended.data.audit, orderId).map(({ amount, voided }) => [amount, voided]),
    [[50000, true], [20000, false]]);
  assert.equal(ended.meta.revision, 6);
  return { total, paid, refundActive: 20000, cashRetained: 42000, debt: 0, debtAfterTwoRefunds: 8000,
    stock, revision: ended.meta.revision, replayChecked: true, siblingUnchanged: true };
}
