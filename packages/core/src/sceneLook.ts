/**
 * [fork] How a scene looks: its symbol by keywords in the name (German and English), its Glas colour by that symbol.
 * One rule for the overview, the room and the scenes page, and for the native app (`SceneLook.swift`, golden cases
 * `sceneLook.json`). The first rule that matches wins, so the specific ones ("Morgenkaffee", "Filmabend") stand first.
 */

/** lucide names */
export type SceneIconName =
  | 'coffee' | 'tv' | 'cooking-pot' | 'log-out' | 'house' | 'users' | 'party-popper' | 'book-open' | 'sun' | 'moon' | 'sunset' | 'music-2' | 'sparkles';

export type SceneTone = 'yellow' | 'orange' | 'purple' | 'indigo' | 'blue' | 'teal';

interface Rule {
  icon: SceneIconName;
  /** anywhere in the name */
  has?: readonly string[];
  /** at the start of a word */
  starts?: readonly string[];
}

/** Replaced in the name first: a room says nothing about the scene, Christmas is no night, "Feierabend" no party. */
const NOISE: readonly (readonly [string, string])[] = [
  ['schlafzimmer', ' '],
  ['bedroom', ' '],
  ['arbeitszimmer', ' '],
  ['weihnacht', ' '],
  ['hello', ' '],
  ['feierabend', ' abend '],
];

const SCENE_RULES: readonly Rule[] = [
  { icon: 'coffee', has: ['coffee', 'kaffee', 'breakfast', 'frühstück'] },
  { icon: 'tv', has: ['movie', 'cinema', 'kino', 'film', 'fernseh'], starts: ['tv'] },
  { icon: 'cooking-pot', has: ['kochen', 'cooking', 'abendessen', 'mittagessen', 'dinner'], starts: ['cook', 'essen'] },
  { icon: 'log-out', has: ['abwesend', 'verlassen', 'leaving'], starts: ['away', 'leave', 'urlaub', 'vacation'] },
  { icon: 'book-open', has: ['homeoffice', 'study', 'focus', 'fokus', 'lesen', 'konzentr'], starts: ['read', 'lern', 'arbeit'] },
  { icon: 'house', has: ['heimkomm', 'nachhause', 'nach hause', 'welcome', 'willkommen'], starts: ['ankommen', 'arriv', 'zuhause', 'home'] },
  { icon: 'users', has: ['besprechung', 'meeting', 'konferenz'] },
  { icon: 'party-popper', has: ['party', 'music', 'musik'], starts: ['feier'] },
  { icon: 'sun', has: ['morning', 'sunrise', 'wake', 'aufwachen', 'aufstehen', 'morgen', 'sonnenaufgang'], starts: ['hell', 'bright', 'tag'] },
  { icon: 'moon', has: ['night', 'sleep', 'schlaf', 'nacht'], starts: ['bed', 'bett'] },
  { icon: 'sunset', has: ['relax', 'chill', 'calm', 'entspann', 'gemütlich', 'sunset', 'sonnenuntergang', 'abend'] },
  { icon: 'music-2', has: ['concert', 'konzert', 'audio', 'sound'] },
];

const TONES: Partial<Record<SceneIconName, SceneTone>> = {
  sun: 'yellow',
  moon: 'indigo',
  sunset: 'orange',
  coffee: 'orange',
  'cooking-pot': 'orange',
  tv: 'purple',
  'party-popper': 'purple',
  'book-open': 'blue',
  users: 'blue',
  'music-2': 'teal',
  'log-out': 'teal',
  house: 'teal',
};

/** The plain sparkles go by position, so that neighbours differ. */
const BY_INDEX: readonly SceneTone[] = ['yellow', 'purple', 'orange', 'indigo'];

export function sceneIconName(name: string): SceneIconName {
  let n = name.toLowerCase();
  for (const [word, by] of NOISE) n = n.replaceAll(word, by);
  const words = n.split(/[^\p{L}]+/u);
  const rule = SCENE_RULES.find(
    (r) => (r.has ?? []).some((w) => n.includes(w)) || (r.starts ?? []).some((w) => words.some((x) => x.startsWith(w)))
  );
  return rule?.icon ?? 'sparkles';
}

export function sceneTone(name: string, index: number): SceneTone {
  return TONES[sceneIconName(name)] ?? BY_INDEX[index % BY_INDEX.length]!;
}
