import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import {
  isChangeOn,
  switchableChanges,
  switchChange,
} from "discourse/admin/lib/upcoming-change-switch";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Spike: an upcoming change that turns part of a feature on (Anniversaries'
// Rewind): a checkbox saved with its form, as the feature's other settings, and
// a link to the change's announcement. A whole feature that is an upcoming
// change has its switch in the page's header instead (AdminFeatureToggle).
export default class AdminFeatureUpcomingChange extends Component {
  @service adminFeatureToggles;
  @service adminSiteSettingStore;
  @service site;
  @service toasts;

  @tracked change = null;
  @tracked loaded = false;

  get heading() {
    return this.args.heading
      ? i18n(this.args.heading)
      : this.change?.humanized_name;
  }

  @cached
  get formData() {
    return { enabled: isChangeOn(this.change) };
  }

  get learnMoreUrl() {
    return this.change?.upcoming_change.learn_more_url;
  }

  @action
  async load() {
    const changes = await switchableChanges();
    this.change = changes.find(({ setting }) => setting === this.args.setting);
    this.loaded = true;
  }

  @action
  async save({ enabled }) {
    if (enabled === this.formData.enabled) {
      return;
    }
    try {
      await switchChange(this.change, enabled, this.site);
      this.adminSiteSettingStore.invalidateCache();
      this.adminFeatureToggles.saved({ [this.args.setting]: enabled });
      this.change = {
        ...this.change,
        value: enabled,
        upcoming_change: {
          ...this.change.upcoming_change,
          enabled_for: enabled ? "everyone" : "no_one",
        },
      };
      this.toasts.success({
        duration: "short",
        data: { message: i18n("saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      {{#if this.change}}
        <AdminConfigAreaCard
          class="admin-feature-upcoming-change"
          data-setting={{@setting}}
          @translatedHeading={{this.heading}}
        >
          <:content>
            <Form @data={{this.formData}} @onSubmit={{this.save}} as |form|>
              <form.Field
                @format="full"
                @name="enabled"
                @title={{this.change.humanized_name}}
                @type="checkbox"
                as |field|
              >
                <field.Control>
                  {{#if this.change.description}}
                    {{trustHTML this.change.description}}
                  {{/if}}
                  {{#if this.learnMoreUrl}}
                    <a
                      class="admin-feature-upcoming-change__learn-more"
                      href={{this.learnMoreUrl}}
                      rel="noopener noreferrer"
                      target="_blank"
                    >{{i18n "admin.new_navigation.upcoming_change.learn_more"}}
                      {{dIcon "up-right-from-square"}}</a>
                  {{/if}}
                </field.Control>
              </form.Field>
              <form.Submit @label="save" />
            </Form>
          </:content>
        </AdminConfigAreaCard>
      {{/if}}
    </AdminLoadedContent>
  </template>
}
