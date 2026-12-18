import EmailSelect from "discourse/components/user-preferences/email-select";
import { i18n } from "discourse-i18n";

const OPTIONS = ["when_away", "never"].map((value) => ({
  name: i18n(`chat.email_frequency.${value}`),
  value,
}));

const ChatEmailFrequency = <template>
  <EmailSelect
    @form={{@outletArgs.form}}
    @name="chat_email_frequency"
    @options={{OPTIONS}}
    @title={{i18n "chat.email_frequency.title"}}
  />
</template>;

export default ChatEmailFrequency;
