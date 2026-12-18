import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Textarea } from "@ember/component";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DSaveControls from "discourse/ui-kit/d-save-controls";
import { i18n } from "discourse-i18n";

// The robots.txt editor, shared by /admin/customize/robots and the
// Tracking & SEO › Robots.txt section. `@model` is the
// /admin/customize/robots response. A section names itself, so it passes
// `@hideTitle`, and hears through `@onOverriddenChange` whether the site
// uses its own file.
export default class AdminRobotsTxtForm extends Component {
  @tracked robotsTxt;
  @tracked savedRobotsTxt;
  @tracked overridden;
  @tracked isSaving = false;
  @tracked saved = false;

  constructor() {
    super(...arguments);
    this.robotsTxt = this.savedRobotsTxt = this.args.model.robots_txt;
    this.overridden = this.args.model.overridden;
  }

  get saveDisabled() {
    return this.robotsTxt === this.savedRobotsTxt;
  }

  @action
  save() {
    return this.#update("PUT", { robots_txt: this.robotsTxt });
  }

  @action
  reset() {
    return this.#update("DELETE");
  }

  async #update(type, data) {
    this.isSaving = true;
    this.saved = false;
    try {
      const result = await ajax("/admin/customize/robots.json", { type, data });
      this.robotsTxt = this.savedRobotsTxt = result.robots_txt;
      this.overridden = result.overridden;
      this.saved = true;
      this.args.onOverriddenChange?.(this.overridden);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isSaving = false;
    }
  }

  <template>
    <div class="robots-txt-edit">
      {{#unless @hideTitle}}
        <h3>{{i18n "admin.customize.robots.title"}}</h3>
      {{/unless}}
      <p>{{i18n "admin.customize.robots.warning"}}</p>
      {{#if this.overridden}}
        <div class="overridden">
          {{i18n "admin.customize.robots.overridden"}}
        </div>
      {{/if}}
      <Textarea class="robots-txt-input" @value={{this.robotsTxt}} />
      <DSaveControls
        @action={{this.save}}
        @model={{this}}
        @saved={{this.saved}}
        @saveDisabled={{this.saveDisabled}}
      >
        <DButton
          class="btn-default"
          @action={{this.reset}}
          @disabled={{not this.overridden}}
          @icon="arrow-rotate-left"
          @label="admin.settings.reset"
        />
      </DSaveControls>
    </div>
  </template>
}
