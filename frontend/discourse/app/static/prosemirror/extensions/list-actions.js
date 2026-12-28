import { i18n } from "discourse-i18n";
import formatBlock from "../lib/format-block.js";

/**
 * The list a handle target belongs to: the node itself for a list, its parent
 * for an item.
 */
function listAt({ node, pos, view }) {
  const { schema, doc } = view.state;
  const isList =
    node.type === schema.nodes.bullet_list ||
    node.type === schema.nodes.ordered_list;

  if (isList) {
    return { node, pos };
  }

  const $pos = doc.resolve(pos);

  return { node: $pos.parent, pos: $pos.before() };
}

function listActions(params) {
  const { schema } = params.view.state;
  const list = listAt(params);
  const { node } = list;
  const { bullet_list, ordered_list } = schema.nodes;
  if (
    !bullet_list ||
    !ordered_list ||
    (node.type !== bullet_list && node.type !== ordered_list)
  ) {
    return [];
  }
  const { tight } = node.attrs;

  return [
    {
      icon: "list-ul",
      label: i18n("composer.ulist_title"),
      className: "composer-node-menu__bullet-list",
      active: node.type === schema.nodes.bullet_list,
      announcement: i18n("composer.node.changed_to_bullet_list"),
      action: () => formatBlock(params, bullet_list, { tight }, list),
    },
    {
      icon: "list-ol",
      label: i18n("composer.olist_title"),
      className: "composer-node-menu__ordered-list",
      active: node.type === schema.nodes.ordered_list,
      announcement: i18n("composer.node.changed_to_ordered_list"),
      action: () =>
        formatBlock(
          params,
          ordered_list,
          { order: node.attrs.order ?? 1, tight },
          list
        ),
    },
    {
      icon: "list",
      label: i18n("composer.node.compact_list"),
      className: "composer-node-menu__compact-list",
      active: tight,
      announcement: i18n(
        tight ? "composer.node.list_loosened" : "composer.node.list_tightened"
      ),
      action: () =>
        formatBlock(params, node.type, { ...node.attrs, tight: !tight }, list),
    },
  ];
}

/** @type {import("discourse/lib/composer/rich-editor-extensions").RichEditorExtension} */
const extension = {
  markdownItRules: ["list"],
  nodeActions: {
    list_item: listActions,
    bullet_list: listActions,
    ordered_list: listActions,
  },
};

export default extension;
