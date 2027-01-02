import { isCodeEditorHtml } from "discourse/lib/code-editor-clipboard";

/** @type {RichEditorExtension} */
const extension = {
  plugins({
    pmState: { Plugin },
    pmModel: { Fragment, Slice },
    utils: { convertFromMarkdown, splitNonEmptyLines, buildListNode },
  }) {
    function buildListSlice(schema, listType, lines) {
      const listNode = buildListNode(schema, listType, lines);
      return Slice.maxOpen(Fragment.from(listNode));
    }

    function getEmptyListPasteContext(view) {
      const { selection, schema } = view.state;

      if (!selection.empty) {
        return null;
      }

      const { $from } = selection;

      for (let depth = $from.depth; depth > 1; depth--) {
        const node = $from.node(depth);

        if (node.type !== schema.nodes.list_item) {
          continue;
        }

        const parentList = $from.node(depth - 1);
        const isSupportedList =
          parentList.type === schema.nodes.bullet_list ||
          parentList.type === schema.nodes.ordered_list;
        const isEmptyParagraph =
          node.childCount === 1 &&
          node.firstChild?.type === schema.nodes.paragraph &&
          node.firstChild.content.size === 0;

        if (isSupportedList && isEmptyParagraph && $from.parentOffset === 0) {
          return { listType: parentList.type.name };
        }

        return null;
      }

      return null;
    }

    function sliceFromText(view, text) {
      const listContext = view && getEmptyListPasteContext(view);

      if (listContext) {
        const lines = splitNonEmptyLines(text);

        if (lines.length > 1) {
          return buildListSlice(view.state.schema, listContext.listType, lines);
        }
      }

      const doc = convertFromMarkdown(text);
      return Slice.maxOpen(Fragment.from(doc.content));
    }

    return new Plugin({
      props: {
        clipboardTextParser(text, $context, plain, view) {
          return sliceFromText(view, text);
        },
        handleDOMEvents: {
          // Editor clipboard HTML is only a highlighted rendering of the
          // source text; parse the source as Markdown instead of the HTML.
          paste(view, event) {
            const html = event.clipboardData?.getData("text/html");
            if (!html || !isCodeEditorHtml(html)) {
              return false;
            }
            const text = event.clipboardData.getData("text/plain");
            if (!text) {
              return false;
            }
            event.preventDefault();
            view.dispatch(
              view.state.tr
                .replaceSelection(sliceFromText(view, text))
                .scrollIntoView()
            );
            return true;
          },
        },
      },
    });
  },
};

export default extension;
