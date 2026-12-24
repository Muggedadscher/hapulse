import { describe, expect, it } from 'vitest';
import { linkedPersonName } from '../src/lib/personName';

// [fork] The person of a Home Assistant user (lib/personName.ts).

const person = (entity_id: string, attributes: Record<string, unknown>) => ({ entity_id, attributes });

describe('personName', () => {
  it('finds the linked person by friendly name or id', () => {
    const list = [
      person('light.x', { user_id: 'u1', friendly_name: 'Lamp' }),
      person('person.bob', { user_id: 'u2', friendly_name: 'Bob' }),
      person('person.alice', { user_id: 'u1' }),
    ];
    expect(linkedPersonName(list, 'u1')).toBe('alice');
    expect(linkedPersonName(list, 'u2')).toBe('Bob');
    expect(linkedPersonName(list, 'u3')).toBeUndefined();
  });
});
