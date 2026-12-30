import Component from "@glimmer/component";
import { action } from "@ember/object";
import DSelectTopic from "discourse/ui-kit/select/recipes/topics/d-select-topic";
import { i18n } from "discourse-i18n";

export default class AdminMemberOnboardingTopicDestination extends Component {
  get selectedId() {
    const match = this.args.value
      ?.split(/[?#]/)[0]
      .match(/^\/t\/(?:[^/]+\/)?(\d+)(?:\/|$)/);
    return match ? Number(match[1]) : null;
  }

  @action
  selectTopic(id, topic) {
    this.args.onChange(id ? `/t/${topic.slug || "-"}/${id}` : "");
  }

  <template>
    <DSelectTopic
      @disabled={{@disabled}}
      @id={{@id}}
      @onChange={{this.selectTopic}}
      @texts={{hash
        ariaLabel=(i18n "admin.config.member_onboarding.links.topic")
      }}
      @value={{this.selectedId}}
    />
  </template>
}
