/**
 * [fork] The person of a Home Assistant user (no React).
 */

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
