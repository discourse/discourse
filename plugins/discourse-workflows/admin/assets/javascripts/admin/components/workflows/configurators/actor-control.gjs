import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import ComboBox from "discourse/select-kit/components/combo-box";
import UserChooser from "discourse/select-kit/components/user-chooser";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";
import {
  ACTOR_KIND,
  actorKindForValue,
  ANONYMOUS_ACTOR,
  SYSTEM_ACTOR,
} from "../../../lib/workflows/actor.js";
import ExpressionWrapper from "./expression-wrapper.gjs";

const KIND_OPTIONS = [
  { id: ACTOR_KIND.system, name: i18n("discourse_workflows.actor.system") },
  {
    id: ACTOR_KIND.anonymous,
    name: i18n("discourse_workflows.actor.anonymous"),
  },
  { id: ACTOR_KIND.user, name: i18n("discourse_workflows.actor.user") },
];

export default class ActorControl extends Component {
  @service siteSettings;

  @tracked kind = actorKindForValue(this.args.field.value);

  get kindOptions() {
    if (this.args.schema?.control_options?.allow_anonymous === false) {
      return KIND_OPTIONS.filter(({ id }) => id !== ACTOR_KIND.anonymous);
    }

    return KIND_OPTIONS;
  }

  get showUserChooser() {
    return this.kind === ACTOR_KIND.user;
  }

  get username() {
    return this.args.field.value || null;
  }

  @action
  handleKindChange(kind) {
    this.kind = kind;

    if (kind === ACTOR_KIND.system) {
      this.args.field.set(SYSTEM_ACTOR);
    } else if (kind === ACTOR_KIND.anonymous) {
      this.args.field.set(ANONYMOUS_ACTOR);
    } else {
      const current = this.args.field.value;
      this.args.field.set(
        actorKindForValue(current) === ACTOR_KIND.user ? current : ""
      );
    }
  }

  @action
  handleUserChange(usernames) {
    this.args.field.set(usernames[0] || "");
  }

  <template>
    <ExpressionWrapper
      @dynamicValueHint={{@dynamicValueHint}}
      @field={{@field}}
      @placeholder={{@placeholder}}
      @schema={{@schema}}
      @session={{@session}}
      @supportsExpression={{@supportsExpression}}
    >
      <div class="workflows-actor-control">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="workflows-actor-control__kind"
            @clearMode="never"
            @describedBy={{@field.describedBy}}
            @disabled={{@field.disabled}}
            @onChange={{this.handleKindChange}}
            @options={{this.kindOptions}}
            @texts={{hash ariaLabel=@field.title}}
            @value={{this.kind}}
            @variant="static"
          />
        {{else}}
          <ComboBox
            class="workflows-actor-control__kind"
            @content={{this.kindOptions}}
            @nameProperty="name"
            @onChange={{this.handleKindChange}}
            @value={{this.kind}}
            @valueProperty="id"
          />
        {{/if}}

        {{#if this.showUserChooser}}
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectUser
              class="workflows-actor-control__user"
              @clearMode="button"
              @describedBy={{@field.describedBy}}
              @disabled={{@field.disabled}}
              @id={{@field.id}}
              @invalid={{if @field.error true false}}
              @onChange={{legacyPickOne this.handleUserChange}}
              @texts={{hash ariaLabel=@field.title}}
              @value={{this.username}}
            />
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <UserChooser
              class="workflows-actor-control__user"
              @onChange={{this.handleUserChange}}
              @options={{hash maximum=1 excludeCurrentUser=false}}
              @value={{this.username}}
            />
          {{/if}}
        {{/if}}
      </div>
    </ExpressionWrapper>
  </template>
}
