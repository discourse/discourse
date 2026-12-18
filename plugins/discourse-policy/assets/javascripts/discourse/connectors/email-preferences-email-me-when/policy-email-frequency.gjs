import EmailSelect from "discourse/components/user-preferences/email-select";
import { i18n } from "discourse-i18n";

const OPTIONS = ["always", "when_away", "never"].map((value) => ({
  name: i18n(
    `discourse_policy.preferences.policy_emails.email_frequency_options.${value}`
  ),
  value,
}));

const PolicyEmailFrequency = <template>
  <EmailSelect
    @form={{@outletArgs.form}}
    @name="policy_email_frequency"
    @options={{OPTIONS}}
    @title={{i18n "discourse_policy.preferences.policy_emails.label"}}
  />
</template>;

export default PolicyEmailFrequency;
