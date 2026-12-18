/* eslint-disable qunit/require-expect */
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { SourceMapGenerator } from "source-map-js";
import { afterEach, expect, test } from "vitest";
import coverage from "../discourse/lib/test-impact-css.js";

let root;
afterEach(() => {
  fs.rmSync(root, { recursive: true, force: true });
});

test("maps only used CSS offsets to source lines across compressed rules", () => {
  root = fs.mkdtempSync(path.join(os.tmpdir(), "css-coverage-"));
  const file = "app/assets/stylesheets/button.scss";
  fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
  fs.writeFileSync(path.join(root, file), ".a {}\n.b {}\n.c {}");
  const sheet = "common_123.css";
  const css = "/*🟢*/\n.a{x:y}.b{x:y}.c{x:y}";
  fs.writeFileSync(path.join(root, sheet), css);
  const map = new SourceMapGenerator({ file: sheet });
  for (let i = 0; i < 3; i++) {
    map.addMapping({
      source: "../" + file,
      original: { line: i + 1, column: 0 },
      generated: { line: 2, column: i * 7 },
    });
  }
  fs.writeFileSync(path.join(root, sheet + ".map"), map.toString());
  const resolve = coverage.cssResolver(root, root);
  const start = css.indexOf(".a");
  expect(
    resolve({
      [sheet]: [
        [start + 14, css.length],
        [start, start + 7],
        [start, start + 7],
      ],
    })
  ).toEqual({ [file]: [1, 3] });
  expect(resolve({ [sheet]: [[start + 7, start + 14]] })).toEqual({
    [file]: [2],
  });
  expect(resolve({ "unmapped.css": [[0, 10]] })).toEqual({});
});
