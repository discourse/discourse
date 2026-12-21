import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import ChannelDetails from "../../../../components/channel-details.gjs";
import InlineChannelForm from "../../../../components/inline-channel-form.gjs";
import SlackProviderSetupForm from "../../../../components/provider-setup-form/slack.gjs";
import TelegramProviderSetupForm from "../../../../components/provider-setup-form/telegram.gjs";
import { PROVIDER_LEARN_MORE_URLS } from "../../../../lib/utilities.js";

const SETUP_HEADING = "chat_integration.provider_settings.setup";
const SETTINGS_HEADING = "chat_integration.provider_settings.title";

const SETUP_FORMS = {
  slack: {
    component: SlackProviderSetupForm,
    settings: [
      "chat_integration_slack_access_token",
      "chat_integration_slack_outbound_webhook_url",
    ],
  },
  telegram: {
    component: TelegramProviderSetupForm,
    settings: ["chat_integration_telegram_access_token"],
  },
};

export default class extends Component {
  @service router;
  @service siteSettings;

  get providerTitle() {
    return i18n(
      `chat_integration.provider.${this.args.controller.model.provider.name}.title`
    );
  }

  get providerLearnMoreUrl() {
    return PROVIDER_LEARN_MORE_URLS[this.args.controller.model.provider.name];
  }

  // With the new admin navigation the page edits the provider's settings,
  // which the server then lists.
  get editsSettings() {
    return (
      this.siteSettings.admin_new_navigation &&
      Boolean(this.args.controller.model.provider.site_settings)
    );
  }

  // The setup dialog's form first, where the provider has one.
  get settingGroups() {
    const { name, site_settings } = this.args.controller.model.provider;
    const setup = SETUP_FORMS[name];
    const groups = setup
      ? [{ id: "setup", heading: SETUP_HEADING, ...setup }]
      : [];
    return [
      ...groups,
      {
        id: "settings",
        heading: SETTINGS_HEADING,
        settings: site_settings.filter((s) => !setup?.settings.includes(s)),
      },
    ];
  }

  @action
  configureProvider() {
    this.router.transitionTo("adminPlugins.show.settings", {
      queryParams: {
        filter: `chat_integration_${this.args.controller.model.provider.name}`,
      },
    });
  }

  <template>
    <DBreadcrumbsItem
      @label={{this.providerTitle @controller.model.provider}}
      @path="/admin/plugins/discourse-chat-integration/providers/{{@controller.model.provider.name}}"
    />

    {{#if @controller.anyErrors}}
      <div class="alert alert-error chat-integration-error-banner">
        {{dIcon "triangle-exclamation"}}
        <span class="error-message">
          {{i18n "chat_integration.channels_with_errors"}}
        </span>
      </div>
    {{/if}}

    <div class="admin-detail">
      <DPageSubheader
        @descriptionLabel={{i18n
          "chat_integration.channels_description"
          provider=this.providerTitle
        }}
        @learnMoreUrl={{this.providerLearnMoreUrl}}
        @titleLabel={{i18n "chat_integration.channels_title"}}
      >
        <:actions as |actions|>
          {{#unless this.editsSettings}}
            <actions.Default
              id="view-provider-settings"
              @action={{fn this.configureProvider @controller.model.provider}}
              @icon="gear"
              @label="chat_integration.view_provider_settings"
              @title="chat_integration.view_provider_settings"
            />
          {{/unless}}
          {{#unless @controller.showNewChannelForm}}
            <actions.Primary
              id="create-channel"
              @action={{@controller.createChannel}}
              @icon="plus"
              @label="chat_integration.add_channel"
              @title="chat_integration.add_channel"
            />
          {{/unless}}
        </:actions>
      </DPageSubheader>

      {{#if @controller.showNewChannelForm}}
        <InlineChannelForm
          @channel={{@controller.newChannel}}
          @onCancel={{@controller.cancelNewChannel}}
          @onSave={{@controller.onChannelSaved}}
          @provider={{@controller.model.provider}}
        />
      {{/if}}

      {{#if @controller.model.channels.content.length}}
        <div class="chat-integration-channel-list">
          {{#each @controller.model.channels.content as |channel|}}
            <ChannelDetails
              @channel={{channel}}
              @createRule={{@controller.createRule}}
              @editRuleWithChannel={{@controller.editRuleWithChannel}}
              @provider={{@controller.model.provider}}
              @refresh={{@controller.refresh}}
              @showError={{@controller.showError}}
              @test={{@controller.testChannel}}
            />
          {{/each}}
        </div>
      {{else}}
        {{#unless @controller.showNewChannelForm}}
          <AdminConfigAreaEmptyList
            @emptyLabel="chat_integration.no_channels"
          />
        {{/unless}}
      {{/if}}

      {{#if this.editsSettings}}
        <section class="chat-integration-provider-settings">
          {{#each (array @controller.model.provider) key="id" as |provider|}}
            <AdminSettingsForm
              @groups={{this.settingGroups}}
              @names={{provider.site_settings}}
            />
          {{/each}}
        </section>
      {{/if}}
    </div>
  </template>
}
