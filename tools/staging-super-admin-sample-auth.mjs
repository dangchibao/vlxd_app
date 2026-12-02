import { AuthLifecycle, checkMembership, finalProfile, stagedProfile, stagedOtherProfile } from './candidate/super_admin/auth-lifecycle.mjs';
import { ApiError } from './candidate/super_admin/core.mjs';
import { hash } from './candidate/super_admin/state.mjs';

export async function sampleAuthLifecycle(backend, profiles, adminUid) {
  const stores = ['bay-hai', 'hai-soc'];
  const clone = value => structuredClone(value ?? null);
  const other = store => stores.find(name => name !== store);
  const asProfile = (state, store, uid) => {
    const row = state.profiles[store].find(item => item.id === uid);
    if (!row) return null;
    const { id, ...value } = row;
    return value;
  };
  function saveProfile(state, store, uid, value) {
    const rows = state.profiles[store].filter(row => row.id !== uid);
    if (value) rows.push({ id: uid, ...value });
    state.profiles[store] = rows;
  }
  if (!backend.state.sampleAccounts) {
    const initial = Object.fromEntries(await Promise.all(stores.map(async store => [store, await profiles.list(store)])));
    await backend.atomic(state => {
      state.profiles = initial;
      state.sampleAccounts = Object.fromEntries(Object.values(initial).flat().map(({ id }) => [id, {
        uid: id, email: `${id}@example.test`, disabled: false, validSince: '0',
      }]));
      state.sampleAuthPlans = {};
      state.sampleAuthReceipts = {};
    });
  }
  const read = async callback => {
    await backend.queue;
    return clone(callback(backend.state));
  };
  const lookupEmail = (state, email) => Object.values(state.sampleAccounts).find(value => value.email === email);
  const auth = {
    byUid: uid => read(state => state.sampleAccounts[uid]),
    byEmail(email) {
      if (!email.endsWith('@example.test')) throw new ApiError(422, 'SAMPLE_EMAIL', 'Dùng email mẫu có đuôi @example.test.');
      return read(state => lookupEmail(state, email));
    },
    create: ({ uid, email, disabled }) => backend.atomic(state => {
      if (lookupEmail(state, email) || Object.hasOwn(state.sampleAccounts, uid)) throw new ApiError(409, 'SAMPLE_EXISTS', 'Tài khoản mẫu đã tồn tại.');
      state.sampleAccounts[uid] = { uid, email, disabled, validSince: '0' };
    }),
    update: (uid, { disabled }) => backend.atomic(state => {
      // The domain validates temporary passwords. The sample account store never retains them.
      if (typeof disabled === 'boolean') state.sampleAccounts[uid].disabled = disabled;
    }),
    revoke: uid => backend.atomic(state => { state.sampleAccounts[uid].validSince = String(Date.now()); }),
    remove: uid => backend.atomic(state => { delete state.sampleAccounts[uid]; }),
  };
  function activePlan(state, plan) {
    const receipt = state.sampleAuthReceipts[plan.id];
    if (receipt?.state !== 'running' || receipt.digest !== plan.digest ||
        hash(asProfile(state, plan.store, plan.uid)) !== hash(stagedProfile(plan)) ||
        hash(asProfile(state, other(plan.store), plan.uid)) !== hash(stagedOtherProfile(plan))) {
      throw new ApiError(409, 'AUTH_REVIEW_REQUIRED', 'Thao tác Auth mẫu cần đối chiếu.');
    }
    return receipt;
  }
  const store = {
    profile: (key, uid) => read(state => asProfile(state, key, uid)),
    save: plan => backend.atomic(state => { state.sampleAuthPlans[plan.id] = plan; }),
    plan: id => read(state => state.sampleAuthPlans[id]),
    status: plan => read(state => state.sampleAuthReceipts[plan.id]),
    claim: plan => backend.atomic(state => {
      const prior = state.sampleAuthReceipts[plan.id];
      if (prior?.state === 'done') return prior;
      if (prior) throw new ApiError(409, 'AUTH_REVIEW_REQUIRED', 'Thao tác Auth mẫu đang xử lý.');
      state.sampleAuthLocks ??= {};
      if (state.sampleAuthLocks[plan.uid]) throw new ApiError(409, 'AUTH_REVIEW_REQUIRED', 'Tài khoản mẫu đang có thao tác chờ.');
      checkMembership(plan, asProfile(state, plan.store, plan.uid), asProfile(state, other(plan.store), plan.uid));
      saveProfile(state, plan.store, plan.uid, stagedProfile(plan));
      if (plan.action === 'delete') saveProfile(state, other(plan.store), plan.uid, stagedOtherProfile(plan));
      state.sampleAuthLocks[plan.uid] = plan.id;
      return state.sampleAuthReceipts[plan.id] = { ...plan, state: 'running' };
    }),
    guard: plan => read(state => activePlan(state, plan)),
    finish: plan => backend.atomic(state => {
      const receipt = activePlan(state, plan);
      const after = finalProfile(plan);
      saveProfile(state, plan.store, plan.uid, after);
      if (plan.action === 'delete') saveProfile(state, other(plan.store), plan.uid, null);
      delete state.sampleAuthLocks[plan.uid];
      return state.sampleAuthReceipts[plan.id] = { ...receipt, after, state: 'done' };
    }),
    history: key => read(state => Object.values(state.sampleAuthReceipts).filter(row => row.store === key).reverse()),
  };
  const profileAdapter = { ...profiles, mode: 'emulator', protected: id => id === adminUid,
    async resolve(email) {
      const account = await auth.byEmail((email ?? '').trim().toLowerCase());
      if (!account || account.disabled) throw new ApiError(422, 'SAMPLE_NOT_FOUND', 'Không tìm thấy tài khoản mẫu hoạt động.');
      return account.uid;
    },
  };
  return { authLifecycle: new AuthLifecycle({ store, auth }), profileAdapter };
}
