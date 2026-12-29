import "core-js/actual/url";
import postcssLightDark from "@csstools/postcss-light-dark-function";
import autoprefixer from "autoprefixer";
import postcss from "postcss";
import postcssNesting from "postcss-nesting";
import rtlcss from "rtlcss";
import rtlcssState from "rtlcss/lib/state.js";
import { browsers } from "../discourse/config/targets.js";
import postcssVariablePrefixer from "./postcss-variable-prefixer.js";
import postcssVariableRenamer from "./postcss-variable-renamer.js";

const postCssProcessor = postcss([
  postcssVariableRenamer(),
  autoprefixer({
    overrideBrowserslist: browsers,
  }),
  postcssLightDark,
  postcssNesting, // Un-nests the native css nesting from postcssLightDark
  postcssVariablePrefixer(),
]);

const rtlProcessor = postcss([
  rtlcss({ blacklist: { rtlcss: { config: true, options: true } } }),
]);

globalThis.postCss = async function (css, map, sourcemapFile, { rtl }) {
  const result = postCssProcessor.process(css, {
    from: "input.css",
    to: "output.css",
    map: {
      prev: map,
      inline: false,
      absolute: false,
      annotation: sourcemapFile,
    },
  });

  if (rtl) {
    // Unclosed directives leak into the next stylesheet until rtlcss 4.6.0.
    rtlcssState.stack.length = 0;
    const { css: rtlCss } = rtlProcessor.process(result.root, {
      from: "input.css",
      map: false,
    });
    return [rtlCss, null];
  }

  return [result.css, result.map?.toString()];
};
