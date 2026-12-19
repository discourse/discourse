import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import SiteSetting from "discourse/admin/models/site-setting";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

const AUTOMATIC = "automatic_topic_heat_values";

export const THRESHOLDS = [
  "topic_views_heat_low",
  "topic_views_heat_medium",
  "topic_views_heat_high",
  "topic_post_like_heat_low",
  "topic_post_like_heat_medium",
  "topic_post_like_heat_high",
];

// Values for THRESHOLDS. Average is the default.
export const PRESETS = {
  quiet: [500, 1000, 2000, 0.3, 0.5, 1],
  average: [1000, 2000, 3500, 0.5, 1, 2],
  busy: [2500, 5000, 10000, 1, 2, 4],
};

const CHOICES = ["automatic", ...Object.keys(PRESETS), "custom"];

export function presetFor(values) {
  if (String(values[AUTOMATIC]) === "true") {
    return "automatic";
  }
  return (
    Object.keys(PRESETS).find((preset) =>
      PRESETS[preset].every((v, i) => Number(values[THRESHOLDS[i]]) === v)
    ) ?? "custom"
  );
}

// Spike: "How hot is hot?" on Discussion › Posting. Choosing a preset saves
// the real heat thresholds, like any other setting on the page; Custom leaves
// them to All settings.
export default class AdminHeatPresets extends Component {
  @service toasts;

  @tracked data;

  customHref = getURL("/admin/all-settings?filter=heat");

  choose = async (preset, { set }) => {
    set("preset", preset);
    if (preset !== "custom") {
      await this.#save(preset);
    }
  };

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      const result = await ajax("/admin/config/site_settings.json", {
        data: { filter_names: [AUTOMATIC, ...THRESHOLDS] },
      });
      const values = Object.fromEntries(
        result.site_settings.map((s) => [s.setting, s.value])
      );
      this.data = { preset: presetFor(values) };
    } catch (error) {
      popupAjaxError(error);
    }
  }

  async #save(preset) {
    const settings = { [AUTOMATIC]: { value: preset === "automatic" } };
    PRESETS[preset]?.forEach((value, i) => {
      settings[THRESHOLDS[i]] = { value };
    });

    try {
      await SiteSetting.bulkUpdate(settings);
      this.toasts.success({
        duration: "short",
        data: { message: i18n("saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <AdminConfigAreaCard
      class="admin-heat-presets"
      @heading="admin.new_navigation.heat.title"
    >
      <:content>
        {{#if this.data}}
          <Form @data={{this.data}} as |form data|>
            <form.Field
              @description={{i18n "admin.new_navigation.heat.description"}}
              @format="full"
              @name="preset"
              @onSet={{this.choose}}
              @showTitle={{false}}
              @title={{i18n "admin.new_navigation.heat.title"}}
              @type="radio-group"
              as |field|
            >
              <field.Control as |radioGroup|>
                {{#each CHOICES as |choice|}}
                  <radioGroup.Radio @value={{choice}} as |radio|>
                    <radio.Title>
                      {{i18n (concat "admin.new_navigation.heat." choice)}}
                    </radio.Title>
                    <radio.Description>
                      {{i18n
                        (concat "admin.new_navigation.heat." choice "_hint")
                      }}
                    </radio.Description>
                  </radioGroup.Radio>
                {{/each}}
              </field.Control>
            </form.Field>

            {{#if (eq data.preset "custom")}}
              <a class="admin-heat-presets__custom" href={{this.customHref}}>
                {{i18n "admin.new_navigation.heat.edit_custom"}}
              </a>
            {{/if}}
          </Form>
        {{/if}}
      </:content>
    </AdminConfigAreaCard>
  </template>
}
