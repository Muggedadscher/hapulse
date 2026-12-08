/**
 * [fork] The overview's greeting as plain rules (no React), so the iOS app can take them over with golden cases
 * (apps/ios/tools/export): which greeting by the hour, and whose name it carries (`useDisplayName` in ha/hooks.ts).
 */

import type { TKey } from '../../i18n/useT';

/** "Guten Morgen" before 12, "Guten Tag" before 17, else "Guten Abend" (local hour 0–23). */
export function greetingKey(hour: number): TKey {
  if (hour < 12) return 'home.greeting.morning';
  if (hour < 17) return 'home.greeting.afternoon';
  return 'home.greeting.evening';
}

export interface PersonLike {
  entity_id: string;
  attributes: Record<string, unknown>;
}

/** A person's name: its friendly name, else the part of the id after the domain. */
export function personName(e: PersonLike): string {
  return (e.attributes['friendly_name'] ?? e.entity_id.split('.')[1]) as string;
}

/** The name of the first `person.*` linked to the user (`attributes.user_id`), in the order given. */
export function linkedPersonName(entities: Iterable<PersonLike>, userId: string): string | undefined {
  for (const e of entities) {
    if (e.entity_id.startsWith('person.') && e.attributes['user_id'] === userId) return personName(e);
  }
  return undefined;
}

/** The name of the first `person.*`, in the order given. */
export function firstPersonName(entities: Iterable<PersonLike>): string | undefined {
  for (const e of entities) {
    if (e.entity_id.startsWith('person.')) return personName(e);
  }
  return undefined;
}

/**
 * The name to greet: the user's own name from the settings, else the linked person, else the Home Assistant
 * account's name, else the first person (each only when it is not `undefined`; an empty name counts).
 */
export function pickDisplayName(
  userName: string | undefined,
  linked: string | undefined,
  account: string | undefined,
  first: string | undefined,
): string | undefined {
  return userName ?? linked ?? account ?? first;
}
