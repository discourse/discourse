const URL_ATTRIBUTE = /(?:href|src|url)$/i;

function toSingleLine(value, name) {
  if (typeof value === "string") {
    return value.replace(/[\r\n]+/g, URL_ATTRIBUTE.test(name) ? "" : " ");
  }

  if (Array.isArray(value)) {
    return value.map((item) => toSingleLine(item, name));
  }

  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, item]) => [key, toSingleLine(item, key)])
    );
  }

  return value;
}

/** @type {RichEditorExtension} */
const extension = {
  plugins({ pmState: { Plugin }, pmModel: { Fragment, Slice } }) {
    const cleanFragment = (fragment) =>
      Fragment.from(fragment.content.map(cleanNode));

    const cleanNode = (node) => {
      const marks = node.marks.map((mark) =>
        mark.type.create(toSingleLine(mark.attrs))
      );

      return node.isText
        ? node.mark(marks)
        : node.type.create(
            toSingleLine(node.attrs),
            cleanFragment(node.content),
            marks
          );
    };

    return new Plugin({
      props: {
        transformPasted: (slice) =>
          new Slice(
            cleanFragment(slice.content),
            slice.openStart,
            slice.openEnd
          ),
      },
    });
  },
};

export default extension;
