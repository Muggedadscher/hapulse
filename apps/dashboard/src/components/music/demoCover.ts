/**
 * [fork] The demo home has no covers: drawn from the title, always the same for the same name, and the same as in the
 * native app (`DemoArt` in apps/ios/App/Sources/Music/MusicCover.swift).
 */

/** background from, background to, shape */
const PALETTES = [
  ['11,61,92', '31,162,166', '246,198,103'], ['43,16,85', '117,151,222', '247,178,217'],
  ['122,31,31', '224,102,47', '255,217,160'], ['15,47,42', '63,155,108', '216,240,176'],
  ['35,35,43', '107,107,128', '232,228,218'], ['64,16,90', '194,52,127', '255,177,153'],
  ['16,51,107', '47,125,225', '191,227,255'], ['90,58,16', '212,154,42', '255,240,194'],
] as const;

function shapeOf(kind: number, from: string): string {
  switch (kind) {
    case 0: return `<path d="M50 14 84 78H16Z"/><circle cx="50" cy="58" r="10" fill="${from}" fill-opacity="1"/>`;
    case 1: return `<circle cx="50" cy="45" r="24"/><rect y="62" width="100" height="38" fill="${from}" fill-opacity=".6"/>`;
    case 2: return '<path d="M0 66C18 50 32 60 50 70 68 80 86 72 100 56V100H0Z"/>';
    case 3: return [12, 20, 28, 36].map((r) => `<circle cx="62" cy="40" r="${r}" class="r"/>`).join('');
    default: return [60, 60, 42, 32, 50].map((h, i) => `<rect x="${14 + 15.5 * i}" y="${80 - h}" width="9" height="${h}" rx="4.5"/>`).join('');
  }
}

export function demoCover(name: string): string {
  const seed = [...name].reduce((s, c) => (s * 31 + c.codePointAt(0)!) & 0xffffff, 7);
  const [from, to, shape] = PALETTES[seed % PALETTES.length]!.map((c) => `rgb(${c})`) as [string, string, string];
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="600" height="600">`
    + `<style>.r{fill:none;stroke:${shape};stroke-opacity:.85;stroke-width:2.2}</style>`
    + `<linearGradient id="g" x2="1" y2="1"><stop stop-color="${from}"/><stop offset="1" stop-color="${to}"/></linearGradient>`
    + `<rect width="100" height="100" fill="url(#g)"/><g fill="${shape}" fill-opacity=".85">${shapeOf(Math.floor(seed / PALETTES.length) % 5, from)}</g></svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
}
