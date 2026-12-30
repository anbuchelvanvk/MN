// Reading Meta's Graph API: shared by the scorecard (meta_insights.js) and the
// Meta Analysis page (meta_analysis.js). Only ever reads. The token goes only
// to Meta, in a header.
const API = 'https://graph.facebook.com/v27.0/';
const API_BRANDS = { mn: 'mn_jewelpark', vadivam: 'vadivam_mn' };
const IST_MS = 5.5 * 3600 * 1000;
const DAY = 24 * 3600 * 1000;

/** An India-time month: { y, m, id, start, end } (start / end in ms). */
function monthOf(y, m) {
  return {
    y, m, id: `${y}_${m}`,
    start: Date.UTC(y, m - 1, 1) - IST_MS,
    end: Date.UTC(y, m, 1) - IST_MS,
  };
}

/** The months to read now: this one, and on its first two days the last one
 * too (its final evening). */
function monthsToRead(now) {
  const d = new Date(now + IST_MS);
  const [y, m] = [d.getUTCFullYear(), d.getUTCMonth() + 1];
  const out = [{ ...monthOf(y, m), current: true }];
  if (d.getUTCDate() <= 2) out.push({ ...(m === 1 ? monthOf(y - 1, 12) : monthOf(y, m - 1)), current: false });
  return out;
}

const isoDay = (ms) => new Date(ms + IST_MS).toISOString().slice(0, 10);

/** A reader of the Graph API. Errors carry Meta's words, never the token. */
function reader(token, fetcher = fetch) {
  return async (path) => {
    const res = await fetcher(API + path, {
      headers: { Authorization: `Bearer ${token}` }, signal: AbortSignal.timeout(25000),
    });
    const body = await res.json().catch(() => ({}));
    if (body.error || !res.ok) {
      const text = String(body.error?.message || `Meta answered ${res.status}`);
      throw new Error(text.split(token).join('[token]').replace(/EAA\w{20,}/g, '[token]').slice(0, 200));
    }
    return body;
  };
}

/** Every row of a list, page by page, until [enough](row). */
async function rows(get, path, enough = () => false) {
  const out = [];
  let after = '';
  for (let page = 0; page < 30; page++) {
    const body = await get(`${path}${after ? `&after=${encodeURIComponent(after)}` : ''}`);
    for (const r of body.data || []) {
      if (enough(r)) return out;
      out.push(r);
    }
    after = body.paging?.next ? body.paging?.cursors?.after || '' : '';
    if (!after) return out;
  }
  throw new Error('Too many pages from Meta');
}

module.exports = { API_BRANDS, DAY, monthOf, monthsToRead, isoDay, reader, rows };
