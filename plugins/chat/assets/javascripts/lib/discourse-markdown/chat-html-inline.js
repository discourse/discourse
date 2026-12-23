// note that allow lister will run on top of it, so if a tag is allowed here but not on
// the allow list, then it won't show up

const CHAT_HTML_REGEXP = /<(?:[!?]|\/?(?:kbd|mark|br)[\s/>])/y;

export function setup(helper) {
  helper.registerPlugin((md) => {
    if (md.options.discourse.features["chat-html-inline"]) {
      const { fn: htmlInlineRule } = md.inline.ruler.__rules__.find(
        (rule) => rule.name === "html_inline"
      );

      md.inline.ruler.push("chat-html-inline", (state, silent) => {
        CHAT_HTML_REGEXP.lastIndex = state.pos;
        return (
          CHAT_HTML_REGEXP.test(state.src) && htmlInlineRule(state, silent)
        );
      });
    }
  });
}
