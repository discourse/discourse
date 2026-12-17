import { schema } from "prosemirror-markdown";
import { i18n } from "discourse-i18n";
import formatBlock from "../lib/format-block.js";

const LEVELS = [1, 2, 3, 4];

// The topic title is the post's level 1, so an in-post heading starts below it.
const DEFAULT_LEVEL = 2;

/** Paragraph and heading are the same inline content under a different node. */
function paragraphActions(params) {
  const { heading } = params.view.state.schema.nodes;

  return [
    {
      icon: `discourse-h${DEFAULT_LEVEL}`,
      label: i18n("composer.heading_level_n", { levelNumber: DEFAULT_LEVEL }),
      className: "composer-node-menu__heading",
      announcement: i18n("composer.node.changed_to_heading", {
        levelNumber: DEFAULT_LEVEL,
      }),
      action: () => formatBlock(params, heading, { level: DEFAULT_LEVEL }),
    },
  ];
}

function headingActions(params) {
  const { node, view } = params;
  const { paragraph, heading } = view.state.schema.nodes;

  return [
    {
      icon: "discourse-text",
      label: i18n("composer.heading_level_paragraph"),
      className: "composer-node-menu__paragraph",
      announcement: i18n("composer.node.changed_to_paragraph"),
      action: () => formatBlock(params, paragraph),
    },
    ...LEVELS.map((level) => ({
      icon: `discourse-h${level}`,
      label: i18n("composer.heading_level_n", { levelNumber: level }),
      className: `composer-node-menu__heading-${level}`,
      active: node.attrs.level === level,
      announcement: i18n("composer.node.changed_to_heading", {
        levelNumber: level,
      }),
      action: () => formatBlock(params, heading, { level }),
    })),
  ];
}

/** @type {RichEditorExtension} */
const extension = {
  markdownItRules: ["heading"],
  nodeSpec: {
    heading: {
      ...schema.nodes.heading.spec,
      content: "inline*",
    },
  },

  nodeActions: {
    paragraph: paragraphActions,
    heading: headingActions,
  },
};

export default extension;
