import loadJSDiff from "discourse/lib/load-js-diff";

let diffArrays;

/** Must resolve before `diffHunks` is called, as editor callbacks can't wait for it. */
export async function loadDiff() {
  ({ diffArrays } = await loadJSDiff());
}

/**
 * Lists where two arrays of strings differ, as index ranges into each of them.
 *
 * @param {string[]} before
 * @param {string[]} after
 * @returns {{ start: number, end: number, newStart: number, newEnd: number }[]}
 */
export function diffHunks(before, after) {
  const hunks = [];
  let start = 0;
  let newStart = 0;
  let hunk = null;

  for (const { added, removed, value } of diffArrays(before, after)) {
    if (!added && !removed) {
      start += value.length;
      newStart += value.length;
      hunk = null;
      continue;
    }

    if (!hunk) {
      hunk = { start, end: start, newStart, newEnd: newStart };
      hunks.push(hunk);
    }

    if (removed) {
      start += value.length;
      hunk.end = start;
    } else {
      newStart += value.length;
      hunk.newEnd = newStart;
    }
  }

  return hunks;
}
