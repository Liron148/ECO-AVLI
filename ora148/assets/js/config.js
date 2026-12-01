/**
 * Site configuration — the single place to change business & integration settings.
 * Nothing here is secret: it ships to the browser. Never put API keys here;
 * server-side secrets live in environment variables used by /api/lead.js.
 */
export const CONFIG = {
  /** WhatsApp number in international format, digits only.
   *  TODO(confirm): currently set to Itamar Cohen (investor relations). */
  whatsappNumber: '972545410438',
  whatsappMessage: 'שלום, אשמח לקבל פרטים ומחירון על פרויקט ORA 148 בקפריסין',

  /** Lead form endpoint. Default is the serverless function in /api/lead.js.
   *  Set to '' to disable submission (the form then shows an error with direct-contact fallback). */
  formEndpoint: '/api/lead',

  /** Minimum time (ms) between form render and submit — bots submit instantly. */
  minFillTimeMs: 2500,

  /**
   * Tracking IDs. Leave empty until real IDs exist — nothing is loaded and no
   * consent banner is shown while all are empty.
   * When any is set, a consent banner appears and tools load only after "accept".
   */
  tracking: {
    gtmId: '',          // e.g. 'GTM-XXXXXXX'
    ga4Id: '',          // e.g. 'G-XXXXXXXXXX' (skip if GA4 is configured inside GTM)
    metaPixelId: '',    // e.g. '123456789012345'
    googleAdsId: '',    // e.g. 'AW-123456789'
    googleAdsLeadLabel: '' // conversion label for the lead event
  }
};
