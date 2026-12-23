import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { service } from "@ember/service";
import Description from "discourse/admin/components/site-settings/description";
import Form from "discourse/components/form";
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

/**
 * The first row of Discussion › Advanced's settings list: one choice that drafts the
 * heat settings listed below it, saved with the rest through the "Save N
 * changes" bar. Custom leaves the thresholds to edit in the list.
 */
export default class AdminHeatPresets extends Component {
  @service adminSiteSettingStore;
  @service siteSettingChangeTracker;

  @tracked chosenCustom = false;

  choose = (preset, { set }) => {
    set("preset", preset);
    this.chosenCustom = preset === "custom";
    if (this.chosenCustom) {
      return;
    }
    const [automatic, ...thresholds] = this.settings;
    this.#draft(automatic, String(preset === "automatic"));
    PRESETS[preset]?.forEach((value, i) =>
      this.#draft(thresholds[i], String(value))
    );
  };

  // The list registers the settings once it has loaded them.
  get settings() {
    const settings = [AUTOMATIC, ...THRESHOLDS].map((name) =>
      this.adminSiteSettingStore.get(name)
    );
    return settings.every(Boolean) ? settings : null;
  }

  get data() {
    if (this.chosenCustom) {
      return { preset: "custom" };
    }
    const values = Object.fromEntries(
      this.settings.map((s) => [s.setting, s.buffered.get("value")])
    );
    return { preset: presetFor(values) };
  }

  #draft(setting, value) {
    setting.buffered.set("value", value);
    if (setting.hasPendingChanges) {
      this.siteSettingChangeTracker.add(setting);
    } else {
      this.siteSettingChangeTracker.remove(setting);
    }
  }

  <template>
    {{#if this.settings}}
      <div class="row setting admin-heat-presets">
        <div class="setting-label">
          <div class="setting-label__heading">
            <h3 id="admin-heat-presets-title">{{i18n
                "admin.new_navigation.heat.title"
              }}</h3>
          </div>
        </div>
        <div class="setting-value">
          <Form @data={{this.data}} as |form|>
            <form.Field
              @format="large"
              @name="preset"
              @onSet={{this.choose}}
              @showTitle={{false}}
              @title={{i18n "admin.new_navigation.heat.title"}}
              @type="select"
              as |field|
            >
              <field.Control
                aria-labelledby="admin-heat-presets-title"
                @includeNone={{false}}
                as |select|
              >
                {{#each CHOICES as |choice|}}
                  <select.Option @value={{choice}}>
                    {{i18n (concat "admin.new_navigation.heat." choice)}}
                  </select.Option>
                {{/each}}
              </field.Control>
            </form.Field>
          </Form>
          <Description
            @description={{i18n "admin.new_navigation.heat.description"}}
          />
        </div>
      </div>
    {{/if}}
  </template>
}
