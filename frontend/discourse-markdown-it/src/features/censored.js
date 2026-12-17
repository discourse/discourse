import { applyCensoredRanges, censorFn } from "pretty-text/censored-words";

export const CENSOR_CHAR = String.fromCharCode(9632);

function recurse(tokens, apply) {
  for (const token of tokens) {
    // html_raw is final HTML restored after the sanitizer, so rewriting it here
    // would bypass sanitization
    if (token.type === "html_raw") {
      continue;
    }

    apply(token);
    if (token.children) {
      recurse(token.children, apply);
    }
  }
}

function censorTree(state, censor) {
  if (!state.tokens) {
    return;
  }

  recurse(state.tokens, (token) => {
    if (token._skipCensor) {
      delete token._skipCensor;
      return;
    }

    if (token.content) {
      let content = censor(token.content);
      if (token._censoredRanges) {
        content = applyCensoredRanges(
          content,
          token._censoredRanges,
          CENSOR_CHAR
        );
        delete token._censoredRanges;
      }
      token.content = content;
    }
  });
}

export function setup(helper) {
  helper.registerPlugin((md) => {
    const censoredRegexps = md.options.discourse.censoredRegexp;

    if (Array.isArray(censoredRegexps) && censoredRegexps.length > 0) {
      const censor = censorFn(censoredRegexps, CENSOR_CHAR);
      md.core.ruler.push("censored", (state) => censorTree(state, censor));
    }
  });
}
