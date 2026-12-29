import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { escapeExpression } from "discourse/lib/utilities";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

class LayoutCard extends Component {
  @service designWizard;

  get selected() {
    return this.args.layout.id === this.args.selectedLayout;
  }

  get thumbnailUrl() {
    const { thumbnail_dark_url, thumbnail_light_url } = this.args.layout;
    return this.designWizard.effectiveColorMode === "dark"
      ? thumbnail_dark_url || thumbnail_light_url
      : thumbnail_light_url || thumbnail_dark_url;
  }

  <template>
    <button
      aria-pressed={{if this.selected "true" "false"}}
      class="design-wizard__layout-card {{if this.selected '--selected'}}"
      data-layout={{@layout.id}}
      type="button"
      {{on "click" (fn @onSelect @layout.id)}}
    >
      {{#if this.thumbnailUrl}}
        <img
          alt=""
          class="design-wizard__layout-thumbnail"
          src={{this.thumbnailUrl}}
        />
      {{/if}}
      <span class="design-wizard__layout-name">{{@layout.name}}</span>
      <span class="design-wizard__layout-description">
        {{@layout.description}}
      </span>
    </button>
  </template>
}

export default class DesignWizardLayoutsSection extends Component {
  // the note links to the editor of whichever layout is picked, else the first
  get editorNote() {
    const layout =
      this.args.layouts.find(({ id }) => id === this.args.selectedLayout) ??
      this.args.layouts[0];
    if (!layout?.editor_url) {
      return;
    }

    return trustHTML(
      i18n("design_wizard.layouts.editor_note_html", {
        url: escapeExpression(layout.editor_url),
        editor: escapeExpression(layout.editor_name),
      })
    );
  }

  <template>
    <div class="design-wizard__layout-cards">
      {{#each @layouts key="id" as |layout|}}
        <LayoutCard
          @layout={{layout}}
          @onSelect={{@onSelectLayout}}
          @selectedLayout={{@selectedLayout}}
        />
      {{/each}}
    </div>

    {{#if this.editorNote}}
      <p class="design-wizard__layout-note">
        {{dIcon "circle-info"}}
        <span>{{this.editorNote}}</span>
      </p>
    {{/if}}
  </template>
}
