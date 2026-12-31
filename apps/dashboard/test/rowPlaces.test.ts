// [fork] The speakers side by side over the music page's full width.
import { describe, expect, it } from 'vitest';
import { rowPlaces } from '../src/components/music/MusicParts';

describe('rowPlaces', () => {
  it('fills every row to the edge, the fuller rows first', () => {
    const at = rowPlaces(7, 3);
    expect(at.map((p) => Math.round(p.share))).toEqual([33, 33, 33, 50, 50, 50, 50]);
    expect(at.map((p) => p.first)).toEqual([true, false, false, true, false, true, false]);
    expect(at.map((p) => p.top)).toEqual([true, true, true, false, false, false, false]);
  });
  it('has nothing to place without speakers', () => {
    expect(rowPlaces(0, 3)).toEqual([]);
    expect(rowPlaces(2, 0)).toHaveLength(2);
  });
});
