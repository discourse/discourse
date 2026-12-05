import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const EMAIL_FREQUENCY_OPTIONS = [
  {
    name: i18n(
      "discourse_policy.preferences.policy_emails.email_frequency_options.never"
    ),
    value: "never",
  },
  {
    name: i18n(
      "discourse_policy.preferences.policy_emails.email_frequency_options.when_away"
    ),
    value: "when_away",
  },
  {
    name: i18n(
      "discourse_policy.preferences.policy_emails.email_frequency_options.always"
    ),
    value: "always",
  },
];

export default class PreferencesPolicyEmails extends Component {
  @service siteSettings;

  <template>
    <h3>{{i18n "discourse_policy.preferences.title"}}</h3>

    <div class="control-group policy-setting controls-dropdown">
      <label
        for="user_policy_email_frequency"
        id="user_policy_email_frequency_label"
      >
        {{i18n "discourse_policy.preferences.policy_emails.label"}}
      </label>

      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="user_policy_email_frequency_label"
          @clearMode="never"
          @id="user_policy_email_frequency"
          @onChange={{fn
            (mut @outletArgs.model.user_option.policy_email_frequency)
          }}
          @options={{EMAIL_FREQUENCY_OPTIONS}}
          @value={{@outletArgs.model.user_option.policy_email_frequency}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{EMAIL_FREQUENCY_OPTIONS}}
          @id="user_policy_email_frequency"
          @onChange={{fn
            (mut @outletArgs.model.user_option.policy_email_frequency)
          }}
          @value={{@outletArgs.model.user_option.policy_email_frequency}}
          @valueProperty="value"
        />
      {{/if}}

      {{#if (eq @outletArgs.model.user_option.policy_email_frequency "always")}}
        <div class="control-instructions">
          {{i18n
            "discourse_policy.preferences.policy_emails.always_description"
          }}
        </div>
      {{else if
        (eq @outletArgs.model.user_option.policy_email_frequency "when_away")
      }}
        <div class="control-instructions">
          {{i18n "discourse_policy.preferences.policy_emails.away_description"}}
        </div>
      {{/if}}
    </div>
  </template>
}
