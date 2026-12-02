import { ApiError } from './core.mjs';

export function seedStores() {
  const product = (id, name, price, quantity) => ({ id, code: id, name, size: '60×60', unit: 'm²', secondaryUnit: 'thùng', ratio: 14400, price, supplier: 'ĐỐI TÁC MẪU', minimum: 100000, note: 'DỮ LIỆU DEMO', active: true, images: [], lots: quantity ? [{ id: `LOT-${id}`, area: quantity, reserved: 0, cost: 90000, date: '2026-11-24T00:00:00Z' }] : [] });
  const order = { id: 'DEMO-DH-1', requestId: 'DEMO-REQUEST-1', actor: 'DEMO', customerId: 'DEMO-KH-1', customerName: 'KHÁCH HÀNG DEMO', at: '2026-11-24T03:00:00Z', status: 'Đã bán', subtotal: 288000, ship: 50000, total: 338000, payments: [{ id: 'DEMO-TT-1', amount: 100000 }], lines: [{ productId: 'DEMO-GACH-1', name: 'Gạch demo 60×60', saleQuantity: '2', saleUnit: 'thùng', salePrice: '144000', amount: 288000, area: 28800, unit: 'm²', price: 100000, ratio: 14400, allocations: [{lot: 'LOT-DEMO-GACH-1', area: 28800, cost: 90000}] }] };
  const stores = {
    'bay-hai': { products: [product('DEMO-GACH-1', 'Gạch demo 60×60', 100000, 720000), product('DEMO-GACH-2', 'Gạch demo hết tồn', 120000, 0)], orders: [order], customers: [{ id: 'DEMO-KH-1', name: 'KHÁCH HÀNG DEMO', phone: '0000000000' }] },
    'hai-soc': { products: [product('DEMO-GACH-1', 'Gạch demo cửa hàng đích', 110000, 144000)], orders: [], customers: [] },
  };
  for (const value of Object.values(stores)) {
    for (const collection of ['deliveries','payroll','audit','notifications','stockMoves','requests','businessEntries']) value[collection] ??= [];
    value.schema = 1;
  }
  stores['bay-hai'].requests.push({id:'DEMO-REQUEST-1',orderId:'DEMO-DH-1'});
  return Object.fromEntries(Object.entries(stores).map(([key,data]) => [key,{meta:{revision:1,generation:'DEMO-ONLY'},data}]));
}
export function demoAdapter({backend} = {}) {
  const seed = seedStores();
  const snapshot = async store => backend ? (await backend.snapshots([store]))[store] : structuredClone(seed[store]);
  const rowsFor = async (store, collection) => [...((await snapshot(store)).data[collection] ?? [])].sort((a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
  const wrap = value => ({ id: value.id, revision: 1, value: structuredClone(value) });
  return {
    async authenticate(token) { if (token !== 'demo') throw new ApiError(403, 'ACCESS_DENIED', 'Chỉ dùng phiên demo.'); return { uid: 'DEMO-NOT-A-REAL-ACCOUNT', authTime: Math.floor(Date.now()/1000) }; },
    backend,
    async meta(store='bay-hai') { return (await snapshot(store)).meta; },
    async list(store, collection, { limit, after }) {
      const current = await snapshot(store);
      const rows = [...(current.data[collection] ?? [])].sort((a,b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0).filter(row => !after || row.id > after);
      return { rows: rows.slice(0, limit).map(wrap), next: rows.length > limit ? rows[limit - 1].id : null, meta: current.meta };
    },
    async detail(store, collection, id) {
      const row = (await rowsFor(store, collection)).find(row => row.id === id);
      if (!row) throw new ApiError(404, 'NOT_FOUND', 'Không có dữ liệu demo này.');
      return wrap(row);
    },
    async overview(store) {
      const data = (await snapshot(store)).data;
      return { meta: await this.meta(store), counts: Object.fromEntries(['products','orders','customers','deliveries','stockMoves'].map(collection => [collection,data[collection].length])), financials: null, telemetry: null, backup: null };
    },
    async copyInputs(source, target, ids) {
      return { sourceRows: await Promise.all(ids.map(id => this.detail(source, 'products', id))), targetRows: (await rowsFor(target, 'products')).map(wrap), revisions: { source: await this.meta(source), target: await this.meta(target) } };
    },
  };
}
