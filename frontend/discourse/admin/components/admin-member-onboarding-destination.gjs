import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";
import Category from "discourse/models/category";
import Topic from "discourse/models/topic";
import CategoryChooser from "discourse/select-kit/components/category-chooser";
import TopicChooser from "discourse/select-kit/components/topic-chooser";
import { i18n } from "discourse-i18n";

const PATTERNS = {
  category: /^\/c\/(?:.+\/)?(\d+)\/?$/,
  topic: /^\/t\/(?:[^/]+\/)?(\d+)(?:\/|$)/,
};

export default class AdminMemberOnboardingDestination extends Component {
  @tracked _topic = null;

  constructor() {
    super(...arguments);
    this.#loadTopic();
  }

  get content() {
    return this.selectedId && this._topic?.id === this.selectedId
      ? [this._topic]
      : [];
  }

  get label() {
    return i18n(`admin.config.member_onboarding.links.${this.args.type}`);
  }

  get selectedId() {
    const match = this.args.value
      ?.split(/[?#]/)[0]
      .match(PATTERNS[this.args.type]);
    return match ? Number(match[1]) : null;
  }

  @action
  selectCategory(id) {
    const category = Category.findById(id);
    this.args.onChange(category ? category.path : "");
  }

  @action
  selectTopic(id, topic) {
    this._topic = topic;
    this.args.onChange(id ? `/t/${topic.slug || "-"}/${id}` : "");
  }

  async #loadTopic() {
    const id = this.selectedId;
    if (!id || this.args.type !== "topic") {
      return;
    }
    try {
      const topic = await Topic.find(id, {});
      if (!this.isDestroying && this.selectedId === id) {
        this._topic = topic;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{#if (eq @type "category")}}
      <CategoryChooser
        @disabled={{@disabled}}
        @id={{@id}}
        @onChange={{this.selectCategory}}
        @options={{hash
          clearable=true
          allowUncategorized=true
          none="category.choose"
          headerAriaLabel=this.label
        }}
        @value={{this.selectedId}}
      />
    {{else}}
      <TopicChooser
        @content={{this.content}}
        @disabled={{@disabled}}
        @id={{@id}}
        @onChange={{this.selectTopic}}
        @options={{hash headerAriaLabel=this.label}}
        @value={{this.selectedId}}
      />
    {{/if}}
  </template>
}
