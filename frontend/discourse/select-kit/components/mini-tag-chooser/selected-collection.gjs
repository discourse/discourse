/* eslint-disable ember/no-classic-components */
import { tracked } from "@glimmer/tracking";
import Component from "@ember/component";
import { fn } from "@ember/helper";
import { computed } from "@ember/object";
import { tagName } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import DButton from "discourse/ui-kit/d-button";
import dDiscourseTag from "discourse/ui-kit/helpers/d-discourse-tag";

@tagName("")
export default class SelectedCollection extends Component {
  @tracked _selectedTagsOverride;

  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/mini-tag-chooser/selected-collection is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }

  @computed("collection.content.selectedTags.[]")
  get selectedTags() {
    if (this._selectedTagsOverride !== undefined) {
      return this._selectedTagsOverride;
    }
    return this.collection?.content?.selectedTags;
  }

  set selectedTags(value) {
    this._selectedTagsOverride = value;
  }

  @computed("selectedTags.[]", "selectKit.filter")
  get tags() {
    if (!this.selectedTags) {
      return [];
    }

    let tags = this.selectedTags;
    if (tags.length >= 20 && this.selectKit.filter) {
      tags = tags.filter((t) => t.includes(this.selectKit.filter));
    } else if (tags.length >= 20) {
      tags = tags.slice(0, 20);
    }

    return tags.map((selectedTag) => {
      return {
        value: selectedTag,
        classNames: "selected-tag",
      };
    });
  }

  <template>
    {{#if this.tags}}
      <div class="mini-tag-chooser-selected-collection selected-tags">
        {{#each this.tags as |tag|}}
          <DButton
            class={{tag.classNames}}
            tabindex="0"
            @action={{fn this.selectKit.deselect tag.value}}
            @icon="xmark"
            @translatedTitle={{tag.value}}
          >
            {{dDiscourseTag tag.value noHref=true}}
          </DButton>
        {{/each}}
      </div>
    {{/if}}
  </template>
}
