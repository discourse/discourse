const REGEX = /\[( |x)?\]/gi;

function getClasses(str) {
  switch (str) {
    case "x":
      return "checked fa fa-square-check-o";
    case "X":
      return "checked permanent fa fa-square-check";
    default:
      return "fa fa-square-o";
  }
}

function addCheckbox(result, content, match, state) {
  const classes = getClasses(match[1]);

  const checkOpenToken = new state.Token("check_open", "span", 1);
  checkOpenToken.attrs = [["class", `chcklst-box ${classes}`]];
  result.push(checkOpenToken);

  const checkCloseToken = new state.Token("check_close", "span", -1);
  result.push(checkCloseToken);
}

function applyCheckboxes(content, state) {
  let match;
  let result = null;
  let pos = 0;

  while ((match = REGEX.exec(content))) {
    if (match.index > pos) {
      result = result || [];
      const token = new state.Token("text", "", 0);
      token.content = content.slice(pos, match.index);
      result.push(token);
    }

    pos = match.index + match[0].length;

    result = result || [];
    addCheckbox(result, content, match, state);
  }

  if (result && pos < content.length) {
    const token = new state.Token("text", "", 0);
    token.content = content.slice(pos);
    result.push(token);
  }

  return result;
}

function processChecklist(state) {
  let i,
    j,
    l,
    tokens,
    token,
    blockTokens = state.tokens,
    nesting = 0;

  for (j = 0, l = blockTokens.length; j < l; j++) {
    if (blockTokens[j].type !== "inline") {
      continue;
    }
    tokens = blockTokens[j].children;
    const replacements = new Map();

    // We scan from the end, to keep position when new tags are added.
    // Use reversed logic in links start/end match
    for (i = tokens.length - 1; i >= 0; i--) {
      token = tokens[i];

      nesting += token.nesting;

      if (token.type === "text" && nesting === 0) {
        const processed = applyCheckboxes(token.content, state);
        if (processed) {
          replacements.set(i, processed);
        }
      }
    }

    blockTokens[j].children =
      state.md.options.discourse.helpers.applyReplacements(
        tokens,
        replacements
      );
  }
}

export function setup(helper) {
  helper.registerOptions((opts, siteSettings) => {
    opts.features["checklist"] = !!siteSettings.checklist_enabled;
  });

  helper.allowList([
    "span.chcklst-stroked",
    "span.chcklst-box fa fa-square-o",
    "span.chcklst-box checked fa fa-square-check-o",
    "span.chcklst-box checked permanent fa fa-square-check",
  ]);

  helper.registerPlugin((md) =>
    md.core.ruler.before("text_join", "checklist", processChecklist)
  );
}
