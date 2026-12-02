import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AccessNotice from "discourse/components/access-notice";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import RegionInput from "../../components/region-input.js";
import SelectRegion from "../../components/select-region.gjs";
import { TIME_ZONE_TO_REGION } from "../../lib/regions.js";

export default class Region extends Component {
  static shouldRender(args, { siteSettings }) {
    return siteSettings.discourse_events_enabled;
  }

  @service siteSettings;

  @action
  onChange(value) {
    this.args.outletArgs.model.set("custom_fields.holidays-region", value);
  }

  @action
  useCurrentRegion() {
    this.args.outletArgs.model.set(
      "custom_fields.holidays-region",
      TIME_ZONE_TO_REGION[moment.tz.guess()] || "us"
    );
  }

  <template>
    <div class="control-group region">
      <label class="control-label" id="user-holidays-region-label">
        {{i18n "discourse_events.region.title"}}
      </label>

      <div class="controls">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <SelectRegion
            @ariaLabelledBy="user-holidays-region-label"
            @noneOption={{true}}
            @onChange={{this.onChange}}
            @value={{@outletArgs.model.custom_fields.holidays-region}}
          />
        {{else}}
          <RegionInput
            @allowNoneRegion={{true}}
            @onChange={{this.onChange}}
            @value={{@outletArgs.model.custom_fields.holidays-region}}
          />
        {{/if}}
      </div>

      <AccessNotice @kind="self" @user={{@outletArgs.model}} as |disabled|>
        <DButton
          class="btn-default"
          @action={{this.useCurrentRegion}}
          @disabled={{disabled}}
          @icon="globe"
          @label="discourse_events.region.use_current_region"
        />
      </AccessNotice>
    </div>
  </template>
}
