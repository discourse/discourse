function sourceRoot(node, doc) {
  while (["MemberExpression", "SubscriptExpression"].includes(node?.name)) {
    node = node.firstChild;
  }
  return node?.name === "VariableName"
    ? doc.sliceString(node.from, node.to)
    : null;
}

function insideDelimiters(tree, pos) {
  for (let node = tree.resolve(pos, -1); node; node = node.parent) {
    if (
      ["Tag", "EndTag", "Interpolation"].includes(node.name) &&
      node.from < pos &&
      (pos < node.to || !["}}", "%}"].includes(node.lastChild?.name))
    ) {
      return true;
    }
  }
  return false;
}

function outerDelimiters(node) {
  let outer;
  for (; node; node = node.parent) {
    if (["Tag", "Interpolation"].includes(node.name)) {
      outer = node;
    }
  }
  return outer;
}

function isClosed(node) {
  return ["}}", "%}"].includes(node?.lastChild?.name);
}

function hasError(node) {
  for (let child = node.firstChild; child; child = child.nextSibling) {
    if (child.type.isError) {
      return true;
    }
  }
  return false;
}

// The placeholder lets the parser recognize an unfinished expression without
// committing an edit or interpreting the template ourselves.
export function liquidDropContext(state, pos, cmLanguage) {
  const placeholder = "__workflow_drop__";
  const probe = state.update({
    changes: { from: pos, insert: placeholder },
  }).state;
  const end = pos + placeholder.length;
  const tree = cmLanguage.ensureSyntaxTree(probe, end);
  if (!tree) {
    return null;
  }

  const { doc } = probe;
  const read = (node) => node && doc.sliceString(node.from, node.to);
  const at = tree.resolve(pos + 1, 0);
  const expression =
    at.name === "VariableName" && at.from === pos && at.to === end;
  if (!expression && at.name !== "Text") {
    return null;
  }
  // Where the placeholder cannot continue a tag, the parser ends the tag
  // early and reads the rest as text.
  const current = cmLanguage.ensureSyntaxTree(state, pos);
  if (!current) {
    return null;
  }
  if (expression) {
    // A value already after the position would be cut off by the new one.
    if (
      isClosed(outerDelimiters(current.resolve(pos, -1))) &&
      !isClosed(outerDelimiters(at))
    ) {
      return null;
    }
  } else if (insideDelimiters(current, pos)) {
    return null;
  }

  const directives = [];
  let container;
  for (let node = at.parent; node; node = node.parent) {
    if (
      ["CommentDirective", "CaptureDirective", "TableDirective"].includes(
        node.name
      )
    ) {
      return null;
    }
    if (!container && ["Tag", "Interpolation"].includes(node.name)) {
      container = node;
    }
    if (node.name === "ForDirective") {
      const tag = node.firstChild;
      if (pos < tag.to) {
        return null;
      }
      if (
        node
          .getChildren("Tag")
          .some((child) => child.from < pos && child.getChild("else"))
      ) {
        return null;
      }
      directives.unshift(node);
    }
  }

  if (expression) {
    if (container?.name === "Tag") {
      const assignment = container.getChild("AssignmentExpression");
      if (
        !container.getChild("echo") &&
        !(assignment && pos > assignment.getChild("AssignOp")?.to)
      ) {
        return null;
      }
    } else if (container?.name !== "Interpolation") {
      return null;
    }
  } else if (container) {
    return null;
  }

  const loops = [];
  for (const directive of directives) {
    const tag = directive.firstChild;
    const binding = tag.getChild("VariableName");
    const source = tag.getChild("in")?.nextSibling;
    const root = sourceRoot(source, doc);
    const path = source && read(source).replace(/\s/g, "");
    const direct = path === "items" || /^inputs\[\d+\]$/.test(path);
    const nested =
      source?.name === "MemberExpression" &&
      loops.some((loop) => loop.name === root);
    if (
      !binding ||
      (!direct && !nested) ||
      (direct && loops.some((loop) => loop.name === root))
    ) {
      return null;
    }
    const name = read(binding);
    if (
      [
        "items",
        "inputs",
        "forloop",
        "vars",
        "execution",
        "site_settings",
      ].includes(name) ||
      (name === "item" &&
        !["items", "inputs[0]"].includes(path) &&
        !loops.some((loop) => ["items", "inputs[0]"].includes(loop.path)))
    ) {
      return null;
    }
    const parameters = tag
      .getChildren("Parameter")
      .map((node) => read(node.getChild("ParameterName")));
    if (
      parameters.some(
        (parameter) => !["reversed", "offset", "limit"].includes(parameter)
      )
    ) {
      return null;
    }
    loops.push({
      name,
      path,
      // The renderer only reverses when the keyword follows the collection.
      reversed: parameters[0] === "reversed",
      // The renderer still applies parameters the parser gave up on, so the
      // loop's index cannot be trusted then.
      offset: parameters.includes("offset") || hasError(tag),
    });
  }

  // A prior write replaces a renderer collection. One to a loop alias leaves
  // the loop's binding in place, but the template then reads as if it changed.
  // Both are declined rather than evaluated.
  const protectedNames = new Set([
    "items",
    "inputs",
    "item",
    "forloop",
    "vars",
    "execution",
    "site_settings",
    ...loops.map((loop) => loop.name),
  ]);
  let overwritten = false;
  tree.iterate({
    to: pos,
    enter: ({ node, name }) => {
      if (name !== "Tag") {
        return;
      }
      const target =
        node.getChild("AssignmentExpression")?.firstChild ??
        (["capture", "increment", "decrement"].some((keyword) =>
          node.getChild(keyword)
        ) &&
          node.getChild("VariableName"));
      if (target && target.to < pos && protectedNames.has(read(target))) {
        overwritten = true;
      }
    },
  });
  return overwritten ? null : { loops, expression };
}
