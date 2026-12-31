// [fork] The scenes page's rooms, with the app's cases (`ScenesPageTests.swift`).
import { describe, expect, it } from 'vitest';
import { sceneWideLast, sceneWideRooms, sceneWideTiles } from '../src/lib/sceneLayout';

describe('the rooms\' columns end together', () => {
  it('evenly split: no room across both', () => {
    expect(sceneWideRooms([1, 1], [2, 2])).toEqual([]);
    expect(sceneWideRooms([3, 1, 1], [6, 2, 2])).toEqual([]);
    expect(sceneWideRooms([2], [3])).toEqual([]);
  });
  it('the three scenes of the last room in one row across both', () => {
    expect(sceneWideRooms([1, 1, 2], [2, 2, 3])).toEqual([2]);
  });
  it('two rooms that differ: both across', () => {
    expect(sceneWideRooms([1, 2], [2, 3])).toEqual([0, 1]);
  });
  it('tiles in a wide room, and its place', () => {
    expect([2, 3, 4, 6, 12].map(sceneWideTiles)).toEqual([4, 3, 4, 3, 4]);
    const isRoom = (id: string) => id.startsWith('room_');
    expect(sceneWideLast(['hero', 'room_a', 'room_b', 'activity'], new Set(['room_a']), isRoom)).toEqual(['hero', 'room_b', 'room_a', 'activity']);
    expect(sceneWideLast(['hero', 'activity'], new Set(['room_a']), isRoom)).toEqual(['hero', 'activity']);
  });
});
