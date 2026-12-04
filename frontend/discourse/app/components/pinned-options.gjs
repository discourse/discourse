import Component from "@glimmer/component";
import { fn, hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const UNPINNED = "unpinned";
const PINNED = "pinned";
const GLOBALLY = "_globally";

class PinnedOptionsTrigger extends Component {
  @service site;

  get showFullTitle() {
    return this.args.showFullTitle ?? true;
  }

  get showCaret() {
    return this.site.desktopView && (this.args.showCaret ?? true);
  }

  get pinnedKey() {
    if (!this.args.value) {
      return UNPINNED;
    }

    if (this.args.topic?.pinned_globally) {
      return `${PINNED}${GLOBALLY}`;
    }

    return PINNED;
  }

  get title() {
    return i18n(`topic_statuses.${this.pinnedKey}.title`);
  }

  get iconName() {
    return this.pinnedKey === UNPINNED ? "thumbtack unpinned" : "thumbtack";
  }

  <template>
    <button
      class={{dConcatClass
        "btn btn-default"
        (if this.showFullTitle "btn-icon-text" "no-text")
      }}
      ...attributes
    >
      {{dIcon this.iconName}}

      {{#if this.showFullTitle}}
        <span class="d-button-label">
          {{this.title}}
        </span>
      {{/if}}

      {{#if this.showCaret}}
        {{dIcon "angle-down" class="pinned-options-btn__caret"}}
      {{/if}}
    </button>
  </template>
}

export default class PinnedOptions extends Component {
  @service site;
  @service siteSettings;

  get options() {
    const globally = this.args.topic?.pinned_globally ? GLOBALLY : "";

    return [
      {
        id: PINNED,
        title: i18n(`topic_statuses.pinned${globally}.title`),
        description: i18n(`topic_statuses.pinned${globally}.help`),
        icon: "thumbtack",
      },
      {
        id: UNPINNED,
        title: i18n("topic_statuses.unpinned.title"),
        description: i18n("topic_statuses.unpinned.help"),
        icon: "thumbtack unpinned",
      },
    ];
  }

  get heldOption() {
    const state = this.args.value ? PINNED : UNPINNED;
    return this.options.find(({ id }) => id === state);
  }

  get showsOnlyIcon() {
    return !(this.args.showFullTitle ?? true);
  }

  get showCaret() {
    return this.site.desktopView && (this.args.showCaret ?? true);
  }

  @action
  registerDmenuApi(api) {
    this.dmenuApi = api;
  }

  @action
  async setPinnedState(value) {
    await this.dmenuApi.close({ focusTrigger: true });
    await this.savePinnedState(value);
  }

  @action
  async savePinnedState(value) {
    const topic = this.args.topic;
    if (value === UNPINNED) {
      await topic.clearPin();
    } else {
      await topic.rePin();
    }
  }

  @action
  isSelectedClass(optionId) {
    const currentValue = this.args.value ? PINNED : UNPINNED;
    return currentValue === optionId ? "-selected" : "";
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        class={{dConcatClass "pinned-options-trigger-btn" @triggerClass}}
        ...attributes
        @clearMode="never"
        @contentClass={{@contentClass}}
        @descriptionField="description"
        @icon={{if this.showsOnlyIcon this.heldOption.icon}}
        @iconField="icon"
        @iconOnly={{this.showsOnlyIcon}}
        @identifier="pinned-options"
        @labelField="title"
        @onChange={{this.savePinnedState}}
        @options={{this.options}}
        @showCaret={{this.showCaret}}
        @texts={{hash ariaLabel=(i18n "topic_statuses.pin_label")}}
        @value={{this.heldOption.id}}
        @variant="static"
      />
    {{else}}
      <DMenu
        ...attributes
        @autofocus={{false}}
        @contentClass={{@contentClass}}
        @identifier="pinned-options"
        @modalForMobile={{true}}
        @onRegisterApi={{this.registerDmenuApi}}
        @triggerClass={{dConcatClass
          "btn-default"
          "pinned-options-trigger-btn"
          @triggerClass
        }}
        @triggerComponent={{component
          PinnedOptionsTrigger
          showFullTitle=@showFullTitle
          showCaret=@showCaret
          value=@value
          topic=@topic
        }}
      >
        <:content>
          <DDropdownMenu as |dropdown|>
            {{#each this.options as |option|}}
              <dropdown.item>
                <DButton
                  class={{dConcatClass
                    "pinned-options-btn"
                    (this.isSelectedClass option.id)
                  }}
                  data-pinned-state={{option.id}}
                  @action={{fn this.setPinnedState option.id}}
                >
                  <div class="pinned-options-btn__icons">
                    {{dIcon option.icon}}
                  </div>
                  <div class="pinned-options-btn__texts">
                    <span class="pinned-options-btn__label">
                      {{option.title}}
                    </span>
                    {{#if option.description}}
                      <span class="pinned-options-btn__description">
                        {{option.description}}
                      </span>
                    {{/if}}
                  </div>
                </DButton>
              </dropdown.item>
            {{/each}}
          </DDropdownMenu>
        </:content>
      </DMenu>
    {{/if}}
  </template>
}
