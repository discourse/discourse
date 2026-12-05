import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const EMAIL_FREQUENCY_OPTIONS = [
  { name: i18n("chat.email_frequency.never"), value: "never" },
  { name: i18n("chat.email_frequency.when_away"), value: "when_away" },
];

export default class PreferencesChatEmails extends Component {
  @service siteSettings;

  <template>
    <h3>{{i18n "chat.heading"}}</h3>

    <div
      class="control-group chat-setting controls-dropdown"
      data-setting-name="user_chat_email_frequency"
    >
      <label
        for="user_chat_email_frequency"
        id="user_chat_email_frequency_label"
      >
        {{i18n "chat.email_frequency.title"}}
      </label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="user_chat_email_frequency_label"
          @clearMode="never"
          @id="user_chat_email_frequency"
          @onChange={{fn
            (mut @outletArgs.model.user_option.chat_email_frequency)
          }}
          @options={{EMAIL_FREQUENCY_OPTIONS}}
          @value={{@outletArgs.model.user_option.chat_email_frequency}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{EMAIL_FREQUENCY_OPTIONS}}
          @id="user_chat_email_frequency"
          @onChange={{fn
            (mut @outletArgs.model.user_option.chat_email_frequency)
          }}
          @value={{@outletArgs.model.user_option.chat_email_frequency}}
          @valueProperty="value"
        />
      {{/if}}
      {{#if
        (eq @outletArgs.model.user_option.chat_email_frequency "when_away")
      }}
        <div class="control-instructions">
          {{i18n "chat.email_frequency.description"}}
        </div>
      {{/if}}
    </div>
  </template>
}
