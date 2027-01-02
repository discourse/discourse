import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import DConfetti from "discourse/ui-kit/d-confetti";

export default class Burst extends Component {
  @tracked bursts = 0;

  @action
  celebrate() {
    this.bursts++;
  }

  <template>
    <div class="styleguide-confetti">
      <DButton
        class="btn-primary"
        @action={{this.celebrate}}
        @label="styleguide.sections.confetti.celebrate"
      />
      {{#if this.bursts}}
        {{#each (array this.bursts) key="@identity"}}
          <DConfetti />
        {{/each}}
      {{/if}}
    </div>
  </template>
}
