import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import MobileNav from "discourse/components/mobile-nav";
import GroupDropdown from "discourse/select-kit/components/group-dropdown";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";

const GROUPS = ["staff", "lounge", "admin"];
const GROUP_RECORDS = GROUPS.map((name) => ({ name }));

export default class GroupNavPillsExample extends Component {
  @service siteSettings;

  @tracked group = "staff";

  @action
  pickGroup(name) {
    this.group = name;
  }

  <template>
    <MobileNav class="group-nav" @desktopClass="nav nav-pills">
      <li class="group-dropdown">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectGroup
            @caretIcon={{hash open="angle-down" closed="angle-right"}}
            @emit="names"
            @identifier="group-dropdown"
            @onChange={{this.pickGroup}}
            @options={{GROUP_RECORDS}}
            @value={{this.group}}
            @variant="button"
          />
        {{else}}
          <GroupDropdown @groups={{GROUPS}} @value="staff" />
        {{/if}}
      </li>

      {{#each @navItems key="name" as |navItem|}}
        <li>
          <a
            class={{if navItem.styleGuideActive "active"}}
            href={{navItem.href}}
          >
            {{navItem.displayName}}
          </a>
        </li>
      {{/each}}
    </MobileNav>
  </template>
}
