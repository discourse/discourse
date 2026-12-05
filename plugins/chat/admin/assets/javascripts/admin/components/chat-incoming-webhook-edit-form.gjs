import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import EmojiPicker from "discourse/components/emoji-picker";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import { i18n } from "discourse-i18n";
import ChatChannelChooser from "discourse/plugins/chat/discourse/components/chat-channel-chooser";
import ChatChannelSelect from "discourse/plugins/chat/discourse/components/chat-channel-select";

export default class ChatIncomingWebhookEditForm extends Component {
  @service toasts;
  @service router;
  @service siteSettings;

  get formData() {
    return {
      name: this.args.webhook?.name,
      description: this.args.webhook?.description,
      username: this.args.webhook?.username,
      chat_channel_id: this.args.webhook?.chat_channel.id,
      emoji: this.args.webhook?.emoji,
    };
  }

  @action
  emojiSelected(setData, emoji) {
    setData("emoji", `:${emoji}:`);
  }

  @action
  resetEmoji(setData) {
    setData("emoji", null);
  }

  @action
  async save(data) {
    try {
      if (this.args.webhook?.id) {
        await ajax(`/admin/plugins/chat/hooks/${this.args.webhook.id}`, {
          data,
          type: "PUT",
        });

        this.toasts.success({
          duration: "short",
          data: {
            message: i18n("chat.incoming_webhooks.saved"),
          },
        });
      } else {
        const webhook = await ajax(`/admin/plugins/chat/hooks`, {
          data,
          type: "POST",
        });

        this.toasts.success({
          duration: "short",
          data: {
            message: i18n("chat.incoming_webhooks.created"),
          },
        });

        this.router
          .transitionTo(
            "adminPlugins.show.discourse-chat-incoming-webhooks.edit",
            webhook
          )
          .then(() => {
            this.router.refresh();
          });
      }
    } catch (err) {
      popupAjaxError(err);
    }
  }

  <template>
    <Form @data={{this.formData}} @onSubmit={{this.save}} as |form|>
      <form.Field
        @name="name"
        @title={{i18n "chat.incoming_webhooks.name"}}
        @type="input"
        @validation="required"
        as |field|
      >
        <field.Control />
      </form.Field>

      <form.Field
        @name="description"
        @title={{i18n "chat.incoming_webhooks.description"}}
        @type="textarea"
        as |field|
      >
        <field.Control />
      </form.Field>

      <form.Field
        @description={{i18n "chat.incoming_webhooks.username_instructions"}}
        @name="username"
        @title={{i18n "chat.incoming_webhooks.username"}}
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>

      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <form.Field
          @name="chat_channel_id"
          @title={{i18n "chat.incoming_webhooks.post_to"}}
          @type="select"
          @validation="required"
          as |field|
        >
          <field.Control
            @clearMode="never"
            @recipe={{component ChatChannelSelect options=@chatChannels}}
          />
        </form.Field>
      {{else}}
        <form.Field
          @name="chat_channel_id"
          @title={{i18n "chat.incoming_webhooks.post_to"}}
          @type="custom"
          @validation="required"
          as |field|
        >
          <field.Control>
            <ChatChannelChooser
              @content={{@chatChannels}}
              @onChange={{field.set}}
              @value={{field.value}}
            />
          </field.Control>
        </form.Field>
      {{/if}}

      <form.Field
        @description={{i18n "chat.incoming_webhooks.emoji_instructions"}}
        @name="emoji"
        @size="large"
        @title={{i18n "chat.incoming_webhooks.emoji"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{#if field.value}}
            {{i18n "chat.incoming_webhooks.current_emoji"}}

            <span class="incoming-chat-webhooks-current-emoji">
              {{dReplaceEmoji field.value}}
            </span>
          {{/if}}

          <form.Row as |row|>
            <row.Col @size={{2}}>
              <EmojiPicker @didSelectEmoji={{fn this.emojiSelected form.set}} />
            </row.Col>
            <row.Col @size={{6}}>
              <DButton
                class="admin-chat-webhooks-clear-emoji"
                @action={{fn this.resetEmoji form.set}}
                @disabled={{not field.value}}
                @label="chat.incoming_webhooks.reset_emoji"
              />
            </row.Col>
          </form.Row>
        </field.Control>
      </form.Field>

      {{#if @webhook.url}}
        <form.Container
          @name="url"
          @subtitle={{i18n "chat.incoming_webhooks.url_instructions"}}
          @title={{i18n "chat.incoming_webhooks.url"}}
        >
          <code>{{@webhook.url}}</code>
        </form.Container>
      {{/if}}

      <form.Submit />
    </Form>
  </template>
}
