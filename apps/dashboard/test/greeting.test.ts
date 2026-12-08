import { describe, expect, it } from 'vitest';
import { firstPersonName, greetingKey, linkedPersonName, pickDisplayName } from '../src/components/home/greeting';

// [fork] The overview's greeting rules (components/home/greeting.ts), shared with the iOS app.

const person = (entity_id: string, attributes: Record<string, unknown>) => ({ entity_id, attributes });

describe('greeting', () => {
  it('greets by the hour', () => {
    expect(greetingKey(0)).toBe('home.greeting.morning');
    expect(greetingKey(11)).toBe('home.greeting.morning');
    expect(greetingKey(12)).toBe('home.greeting.afternoon');
    expect(greetingKey(16)).toBe('home.greeting.afternoon');
    expect(greetingKey(17)).toBe('home.greeting.evening');
    expect(greetingKey(23)).toBe('home.greeting.evening');
  });

  it('finds the linked person, else the first person, by friendly name or id', () => {
    const list = [
      person('light.x', { user_id: 'u1', friendly_name: 'Lamp' }),
      person('person.bob', { user_id: 'u2', friendly_name: 'Bob' }),
      person('person.alice', { user_id: 'u1' }),
    ];
    expect(linkedPersonName(list, 'u1')).toBe('alice');
    expect(linkedPersonName(list, 'u3')).toBeUndefined();
    expect(firstPersonName(list)).toBe('Bob');
    expect(firstPersonName([])).toBeUndefined();
  });

  it('prefers the own name, then the linked person, the account, the first person; an empty name counts', () => {
    expect(pickDisplayName('Me', 'Linked', 'Account', 'First')).toBe('Me');
    expect(pickDisplayName(undefined, 'Linked', 'Account', 'First')).toBe('Linked');
    expect(pickDisplayName(undefined, undefined, 'Account', 'First')).toBe('Account');
    expect(pickDisplayName(undefined, undefined, undefined, 'First')).toBe('First');
    expect(pickDisplayName('', 'Linked', 'Account', 'First')).toBe('');
    expect(pickDisplayName(undefined, undefined, undefined, undefined)).toBeUndefined();
  });
});
