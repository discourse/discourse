/* eslint-disable qunit/require-expect */
import "./postcss.js";
import { expect, test } from "vitest";

function process(css, options) {
  return globalThis.postCss(css, null, "test.css.map", options);
}

test("leaves the direction alone by default", async () => {
  const [css, map] = await process("a { left: 1px; }", { rtl: false });
  expect(css).toBe("a { left: 1px; }\n/*# sourceMappingURL=test.css.map */");
  expect(JSON.parse(map).version).toBe(3);
});

test("flips the direction for RTL", async () => {
  expect(await process("a { left: 1px; }", { rtl: true })).toEqual([
    "a { right: 1px; }",
    null,
  ]);
});

test("flips the output of the other plugins", async () => {
  const [css] = await process(
    "a { box-shadow: 1px 0 light-dark(red, blue); }",
    { rtl: true }
  );
  expect(css).toContain("box-shadow: -1px 0 var(--");
});

test("an unclosed directive does not affect the next stylesheet", async () => {
  await process("/*rtl:begin:ignore*/ a { left: 1px; }", { rtl: true });
  const [css] = await process("a { left: 1px; }", { rtl: true });
  expect(css).toBe("a { right: 1px; }");
});

test("does not run code from a config directive", async () => {
  const [css] = await process(
    `/*! rtl:options:{"blacklist":{}} */
    /*! rtl:config:(globalThis.ran = true, {}) */
    a { left: 1px; }`,
    { rtl: true }
  );
  expect(css).toContain("a { right: 1px; }");
  expect(globalThis.ran).toBe(undefined);
});
