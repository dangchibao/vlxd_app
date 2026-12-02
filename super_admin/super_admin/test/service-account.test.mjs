import test from 'node:test';import assert from 'node:assert/strict';import {generateKeyPairSync,verify} from 'node:crypto';import {googleAuthServiceToken,googleServiceToken} from '../service-account.mjs';
test('server credential exchange signs a short-lived datastore-only assertion, caches token and rejects different projects',async()=>{const {privateKey,publicKey}=generateKeyPairSync('rsa',{modulusLength:2048});const config={type:'service_account',project_id:'vlxd-bay-hai',client_email:'test-only@vlxd-bay-hai.iam.gserviceaccount.com',private_key:privateKey.export({format:'pem',type:'pkcs8'})};let calls=0;const now=1700000000000;const fetcher=async(url,opts)=>{calls++;assert.equal(url,'https://oauth2.googleapis.com/token');const [a,b,c]=opts.body.get('assertion').split('.');assert(verify('RSA-SHA256',Buffer.from(a+'.'+b),publicKey,Buffer.from(c,'base64url')));const payload=JSON.parse(Buffer.from(b,'base64url'));assert.equal(payload.scope,'https://www.googleapis.com/auth/datastore');assert.equal(payload.exp-payload.iat,3600);assert.equal(payload.iss,config.client_email);return Response.json({access_token:'mock-token-for-test-only-12345',token_type:'Bearer',expires_in:3600});};const token=googleServiceToken(JSON.stringify(config),{fetcher,clock:()=>now});assert.deepEqual(await Promise.all([token(),token()]),['mock-token-for-test-only-12345','mock-token-for-test-only-12345']);assert.equal(await token(),'mock-token-for-test-only-12345');assert.equal(calls,1);assert.throws(()=>googleServiceToken(JSON.stringify({...config,project_id:'other'})));});

test('Auth token exchange rejects the Firestore identity and signs with the dedicated Auth identity', async () => {
  const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const config = { type: 'service_account', project_id: 'vlxd-bay-hai',
    client_email: 'vlxd-super-admin-auth@vlxd-bay-hai.iam.gserviceaccount.com',
    private_key: privateKey.export({ format: 'pem', type: 'pkcs8' }) };
  const fetcher = async (url, options) => {
    assert.equal(url, 'https://oauth2.googleapis.com/token');
    const payload = JSON.parse(Buffer.from(options.body.get('assertion').split('.')[1], 'base64url'));
    assert.equal(payload.iss, config.client_email);
    assert.equal(payload.scope, 'https://www.googleapis.com/auth/cloud-platform');
    return Response.json({ access_token: 'synthetic-auth-token-purpose-only', token_type: 'Bearer', expires_in: 600 });
  };
  for (const wrong of [{ client_email: 'vlxd-super-admin@vlxd-bay-hai.iam.gserviceaccount.com' }, { project_id: 'vlxd-staging' }]) {
    assert.throws(() => googleAuthServiceToken(JSON.stringify({ ...config, ...wrong }), { fetcher }));
  }
  assert.equal(await googleAuthServiceToken(JSON.stringify(config), { fetcher })(), 'synthetic-auth-token-purpose-only');
});
