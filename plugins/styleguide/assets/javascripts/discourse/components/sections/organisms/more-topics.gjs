import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import BasicTopicList from "discourse/components/basic-topic-list";
import MoreTopics from "discourse/components/more-topics";
import { withPluginApi } from "discourse/lib/plugin-api";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import StyleguideComponent from "discourse/plugins/styleguide/discourse/components/styleguide/component";
import Controls from "discourse/plugins/styleguide/discourse/components/styleguide/controls";
import Row from "discourse/plugins/styleguide/discourse/components/styleguide/controls/row";
import StyleguideExample from "discourse/plugins/styleguide/discourse/components/styleguide-example";

let TAB_ADDED = false;

export function resetMoreTopicsTab() {
  TAB_ADDED = false;
}

const VARIANTS = [
  { id: "topic", name: "Topic" },
  { id: "pmTopic", name: "Private message" },
];

class OtherTopics extends Component {
  get topics() {
    return this.args.topic?.suggestedTopics?.slice().reverse();
  }

  <template>
    <div class="more-topics__list">
      <h3 class="more-topics__list-title">Other topics</h3>
      <div class="topics">
        <BasicTopicList @listContext="other" @topics={{this.topics}} />
      </div>
    </div>
  </template>
}

export default class MoreTopicsOrganism extends Component {
  @service siteSettings;

  @tracked variant = "topic";

  constructor() {
    super(...arguments);

    if (!TAB_ADDED) {
      withPluginApi((api) => {
        api.registerMoreTopicsTab({
          id: "other-topics",
          name: "Other topics",
          component: OtherTopics,
          condition: () =>
            api.container.lookup("service:router").currentRouteName ===
            "styleguide.show",
        });
      });

      TAB_ADDED = true;
    }
  }

  get currentTopic() {
    return this.args.dummy[this.variant];
  }

  @action
  selectVariant(value) {
    this.variant = value;
  }

  <template>
    <StyleguideExample @title="<MoreTopics>">
      <StyleguideComponent>
        <MoreTopics @topic={{this.currentTopic}} />
      </StyleguideComponent>

      <Controls>
        {{! eslint-disable ember/template-no-potential-path-strings }}
        <Row @name="@topic type">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @clearMode="never"
              @onChange={{this.selectVariant}}
              @options={{VARIANTS}}
              @texts={{hash ariaLabel="Topic type"}}
              @value={{this.variant}}
              @variant="static"
            />
          {{else}}
            <ComboBox
              @content={{VARIANTS}}
              @onChange={{this.selectVariant}}
              @value={{this.variant}}
            />
          {{/if}}
        </Row>
      </Controls>
    </StyleguideExample>
  </template>
}
