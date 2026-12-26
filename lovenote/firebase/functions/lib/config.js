const { defineSecret, defineString } = require('firebase-functions/params');

// Must be the same region as the Realtime Database.
exports.REGION = 'europe-west1';

// The local emulator only fires database triggers registered in us-central1.
exports.TRIGGER_REGION = (process.env.GCLOUD_PROJECT || '').startsWith('demo-') ? 'us-central1' : exports.REGION;

exports.APNS_KEY = defineSecret('APNS_KEY');
exports.APNS_KEY_ID = defineString('APNS_KEY_ID');
exports.APNS_TEAM_ID = defineString('APNS_TEAM_ID');
exports.APP_BUNDLE_ID = defineString('APP_BUNDLE_ID');

exports.REACTIONS = ['❤️', '🥹', '😘', '😂'];
exports.PAPERS = ['yellow', 'pink', 'cream', 'lavender'];
exports.INVITE_TTL_MS = 24 * 60 * 60 * 1000;
