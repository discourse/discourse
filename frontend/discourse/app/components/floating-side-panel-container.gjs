import Component from "@glimmer/component";
import { service } from "@ember/service";

export default class FloatingSidePanelContainer extends Component {
  @service floatingSidePanel;

  <template>
    {{#each (array this.floatingSidePanel.activePanel) as |panel|}}
      {{! #each renders a new panel from scratch when it replaces another }}
      {{#if panel}}
        <panel.component @closePanel={{panel.close}} @model={{panel.model}} />
      {{/if}}
    {{/each}}
  </template>
}
