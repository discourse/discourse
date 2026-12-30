import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import {
  ALL_TAGS_ID,
  NO_TAG_ID,
} from "discourse/ui-kit/select/recipes/tags/d-select-tag-filter";

/**
 * Wraps a select-kit component for a side-by-side demo. It keeps the intentional legacy render
 * quiet and lets a plain `@onChange` callback replace both of select-kit's routing paths.
 *
 * @param {typeof import("discourse/select-kit/components/select-kit").default} Control
 * @returns {typeof Control}
 */
export function comparisonControl(Control) {
  return class extends Control {
    actions = { ...this.actions, onChange: null };
    onChange = null;
    skipLegacyRenderDeprecation = true;
  };
}

/** Two tags both controls start with, so the chips are visible before any interaction. */
export function initialTags() {
  return [
    { id: 1, name: "support", slug: "support" },
    { id: 2, name: "feature", slug: "feature" },
  ];
}

/** One side's held value, with the callbacks the demos pass as `@onChange`. */
export class DemoSelection {
  @tracked item;
  @tracked value;

  constructor(value) {
    this.value = value;
  }

  @action
  update(value) {
    this.value = value;
  }

  /** Keeps the picked record too, for a control that shows only the records it is given. */
  @action
  updateWithItem(value, item) {
    this.value = value;
    this.item = item;
  }

  @action
  updateFilter(value) {
    this.updateTag(value, value);
  }

  @action
  updateTag(id, tag) {
    if (id === ALL_TAGS_ID) {
      this.value = null;
    } else if (id === NO_TAG_ID) {
      this.value = { id: NO_TAG_ID, name: "none" };
    } else {
      this.value = tag;
    }
  }
}
