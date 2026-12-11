import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";
import Topic from "discourse/models/topic";
import TopicChooser from "discourse/select-kit/components/topic-chooser";
import { i18n } from "discourse-i18n";

export default class AdminMemberOnboardingTopicDestination extends Component {
  #topic = tracked(null);

  constructor() {
    super(...arguments);
    this.#loadTopic();
  }

  get content() {
    return this.selectedId && this.#topic.value?.id === this.selectedId
      ? [this.#topic.value]
      : [];
  }

  get selectedId() {
    const match = this.args.value
      ?.split(/[?#]/)[0]
      .match(/^\/t\/(?:[^/]+\/)?(\d+)(?:\/|$)/);
    return match ? Number(match[1]) : null;
  }

  @action
  selectTopic(id, topic) {
    this.#topic.value = topic;
    this.args.onChange(id ? `/t/${topic.slug || "-"}/${id}` : "");
  }

  async #loadTopic() {
    const id = this.selectedId;
    if (!id) {
      return;
    }
    try {
      const topic = await Topic.find(id, {});
      if (!this.isDestroying && this.selectedId === id) {
        this.#topic.value = topic;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <TopicChooser
      @content={{this.content}}
      @disabled={{@disabled}}
      @id={{@id}}
      @onChange={{this.selectTopic}}
      @options={{hash
        headerAriaLabel=(i18n "admin.config.member_onboarding.links.topic")
      }}
      @value={{this.selectedId}}
    />
  </template>
}
