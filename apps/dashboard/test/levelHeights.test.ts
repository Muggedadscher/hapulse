// [fork] What a card can give in the columns that end on one line (app/glas/useLevelGrid.ts).
import { describe, expect, it } from 'vitest';
import { levelHeights } from '../src/app/glas/useLevelGrid';

describe('levelHeights', () => {
  it('a card without a mark has one height', () => {
    expect(levelHeights(300, undefined, [], 0)).toEqual({ heights: [[300, 300]], rows: [] });
  });
  it('a picture gives and takes what it says', () => {
    expect(levelHeights(400, 'area', [], 0, 60, 45)).toEqual({ heights: [[340, 445]], rows: [] });
  });
  it('rows grow by 14 px each', () => {
    expect(levelHeights(200, 'spread', [50, 50, 50], 0)).toEqual({ heights: [[200, 242]], rows: [] });
  });
  it('a list has one range per number of rows, from the fewest to all', () => {
    expect(levelHeights(260, 'rows', [50, 60, 50, 50], 2)).toEqual({ heights: [[160, 188], [210, 252], [260, 316]], rows: [2, 3, 4] });
  });
  it('a list shorter than its fewest rows shows all', () => {
    expect(levelHeights(110, 'rows', [50], 3)).toEqual({ heights: [[110, 124]], rows: [1] });
    expect(levelHeights(60, 'rows', [], 3)).toEqual({ heights: [[60, 60]], rows: [] });
  });
  it('with a line for the rest it counts that line, and never for a single row', () => {
    expect(levelHeights(260, 'rows', [50, 60, 50, 50], 1, 0, 0, 30)).toEqual({ heights: [[130, 144], [190, 218], [260, 316]], rows: [1, 2, 4] });
  });
  it('rows can say how much higher they may be', () => {
    expect(levelHeights(200, 'spread', [50, 50], 0, 0, 20)).toEqual({ heights: [[200, 240]], rows: [] });
  });
});
