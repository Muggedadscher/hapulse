/**
 * [fork] The homes the sign-in page offers instead of asking for an address: a small file on the HAPulse server
 * (`/homes.json`, deploy/proxmox-lxc/README.md), read by the web and the native app. Its addresses belong to the
 * household and never into this repository. Without the file the page asks for the address, as always. DOM-free.
 *
 * { "homes": [{ "name": "Zuhause", "url": "https://ha.example.org" }] }
 */

export const SIGN_IN_HOMES_FILE = 'homes.json';
export const SIGN_IN_HOMES_MAX = 8;

export interface SignInHome {
  name: string;
  url: string;
}

/** http(s), a host, an optional path; no sign-in data, query or fragment. */
const ADDRESS = /^https?:\/\/[^\s/?#@\\]+(\/[^\s?#\\]*)?$/i;

/**
 * Reads the file's text. A server without the file answers with HAPulse's own page, so anything that is not such a list
 * is an empty one; an entry without a name or a usable address is left out, the same address counts once.
 */
export function readSignInHomes(text: string): SignInHome[] {
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    return [];
  }
  const list = (raw as { homes?: unknown } | null)?.homes;
  if (!Array.isArray(list)) return [];
  const homes: SignInHome[] = [];
  for (const entry of list as ({ name?: unknown; url?: unknown } | null)[]) {
    if (typeof entry?.name !== 'string' || typeof entry.url !== 'string') continue;
    const name = entry.name.trim();
    const url = entry.url.trim().replace(/\/+$/, '');
    if (!name || !ADDRESS.test(url) || homes.some((h) => h.url === url)) continue;
    homes.push({ name, url });
    if (homes.length === SIGN_IN_HOMES_MAX) break;
  }
  return homes;
}
