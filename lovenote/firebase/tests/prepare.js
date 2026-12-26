// Creates a throw-away signing key for the fake APNs server. Never a real Apple key.
const { generateKeyPairSync } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).trim().replace(/\n/g, '\\n');
fs.writeFileSync(path.join(__dirname, '../functions/.secret.local'), `APNS_KEY="${pem}"\n`);
fs.writeFileSync(path.join(__dirname, '.fake-apns-public.pem'), publicKey.export({ type: 'spki', format: 'pem' }));
