import { trustHTML } from "@ember/template";
import Form from "discourse/components/form";
import PluginOutlet from "discourse/components/plugin-outlet";
import EmailSelect from "discourse/components/user-preferences/email-select";
import lazyHash from "discourse/helpers/lazy-hash";
import { i18n } from "discourse-i18n";

export default <template>
  <PluginOutlet
    @name="preferences-emails-wrapper"
    @outletArgs={{lazyHash controller=@controller}}
  >
    <Form
      class="email-preferences"
      @data={{@controller.formData}}
      @onSubmit={{@controller.submit}}
      as |form data|
    >
      <form.Section @title={{i18n "user.email_preferences.email_me_when"}}>
        <EmailSelect
          @form={{form}}
          @name="email_messages_level"
          @options={{@controller.emailLevelOptions}}
          @title={{i18n "user.email_preferences.personal_message"}}
        />
        <EmailSelect
          @form={{form}}
          @name="email_level"
          @options={{@controller.emailLevelOptions}}
          @title={{i18n "user.email_preferences.activity"}}
        />
        <PluginOutlet
          @name="email-preferences-email-me-when"
          @outletArgs={{lazyHash form=form model=@controller.model}}
        />
        <p class="email-preferences__note">{{i18n
            "user.email_preferences.only_when_away"
          }}</p>
      </form.Section>

      <form.Section @title={{i18n "user.email_preferences.in_each_email"}}>
        <EmailSelect
          @form={{form}}
          @name="email_previous_replies"
          @options={{@controller.previousRepliesOptions}}
          @title={{i18n "user.email_preferences.previous_replies"}}
        />
        <EmailSelect
          @form={{form}}
          @name="email_in_reply_to"
          @options={{@controller.alwaysOrNever}}
          @title={{i18n "user.email_preferences.in_reply_to"}}
        />
      </form.Section>

      <PluginOutlet
        @name="user-preferences-emails-pref-email-settings"
        @outletArgs={{lazyHash model=@controller.model save=@controller.save}}
      />

      {{#unless @controller.siteSettings.disable_digest_emails}}
        <form.Section @title={{i18n "user.email_activity_summary"}}>
          <EmailSelect
            @disabled={{gt data.mailing_list_frequency 0}}
            @form={{form}}
            @name="digest_frequency"
            @options={{@controller.digestFrequencies}}
            @title={{i18n "user.email_preferences.digest"}}
          />
          <EmailSelect
            @disabled={{or
              (gt data.mailing_list_frequency 0)
              (eq data.digest_frequency 0)
            }}
            @form={{form}}
            @name="include_tl0_in_digests"
            @options={{@controller.alwaysOrNever}}
            @title={{i18n "user.email_preferences.include_new_users"}}
          />
        </form.Section>
      {{/unless}}

      {{#unless @controller.siteSettings.disable_mailing_list_mode}}
        <form.Section @title={{i18n "user.mailing_list_mode.label"}}>
          <EmailSelect
            @description={{trustHTML
              (i18n "user.mailing_list_mode.instructions")
            }}
            @form={{form}}
            @name="mailing_list_frequency"
            @options={{@controller.mailingListOptions}}
            @title={{i18n "user.email_preferences.every_post"}}
          />
          {{#if @controller.model.mailing_list_posts_per_day}}
            <p class="email-preferences__note">{{i18n
                "user.email_preferences.posts_per_day"
                count=@controller.model.mailing_list_posts_per_day
              }}</p>
          {{/if}}
        </form.Section>
      {{/unless}}

      <PluginOutlet
        @name="user-preferences-emails"
        @outletArgs={{lazyHash model=@controller.model save=@controller.save}}
      />
      <PluginOutlet
        @name="user-custom-controls"
        @outletArgs={{lazyHash model=@controller.model}}
      />

      <form.Actions>
        <form.Submit class="save-changes" @label="save" />
        <form.Button
          class="btn-default email-preferences__unsubscribe-from-all"
          @action={{fn form.setProperties @controller.unsubscribedValues}}
          @label="user.email_preferences.unsubscribe_from_all"
        />
        {{#if @controller.saved}}
          <span class="saved">{{i18n "saved"}}</span>
        {{/if}}
      </form.Actions>
    </Form>
  </PluginOutlet>
</template>
