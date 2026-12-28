/* eslint-disable ember/no-tracked-properties-from-args */
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import dIcon from "discourse/ui-kit/helpers/d-icon";

export default class AdminConfigAreaCardSection extends Component {
  @tracked collapsed = this.args.collapsed;

  get headerCaretIcon() {
    return this.collapsed ? "angle-right" : "angle-down";
  }

  @action
  toggleSectionDisplay() {
    this.collapsed = !this.collapsed;
  }

  <template>
    <section class="admin-config-area-card-section" ...attributes>
      {{#if @collapsable}}
        <div
          class="admin-config-area-card-section__header-wrapper collapsable"
          role="button"
          {{on "click" this.toggleSectionDisplay}}
        >
          {{! eslint-disable-next-line ember/template-no-heading-inside-button }}
          <h4 class="admin-config-area-card-section__title">{{@heading}}</h4>
          {{dIcon this.headerCaretIcon}}
        </div>
      {{else}}
        <div class="admin-config-area-card-section__header-wrapper">
          <h4 class="admin-config-area-card-section__title">{{@heading}}</h4>
        </div>
      {{/if}}
      {{#unless this.collapsed}}
        <div class="admin-config-area-card-section__content">
          {{yield to="content"}}
        </div>
      {{/unless}}
    </section>
  </template>
}
