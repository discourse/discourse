/* eslint-disable qunit/require-expect */
import { transformSync } from "@babel/core";
import { expect, test } from "vitest";
import AddLoaderGlobals from "./add-loader-globals.js";

function compile(input) {
  return transformSync(input, {
    configFile: false,
    plugins: [AddLoaderGlobals],
  }).code;
}

test("imports the loader globals a module uses", () => {
  expect(
    compile(`
const Foo = require("discourse/plugins/foo/bar").default;
if (requirejs.entries["foo"]) {}
  `)
  ).toMatchInlineSnapshot(`
    "import { require, requirejs } from "virtual:loader-globals";
    const Foo = require("discourse/plugins/foo/bar").default;
    if (requirejs.entries["foo"]) {}"
  `);
});

test("leaves local bindings of the same name alone", () => {
  expect(
    compile(`
function load(require) { return require("foo"); }
const define = () => {};
define();
  `)
  ).toMatchInlineSnapshot(`
    "function load(require) {
      return require("foo");
    }
    const define = () => {};
    define();"
  `);
});

test("adds nothing when no loader global is used", () => {
  expect(compile(`console.log("hello");`)).toMatchInlineSnapshot(
    `"console.log("hello");"`
  );
});
