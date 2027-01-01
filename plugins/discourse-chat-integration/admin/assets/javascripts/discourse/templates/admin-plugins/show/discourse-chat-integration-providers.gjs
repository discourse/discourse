import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DNavItem from "discourse/ui-kit/d-nav-item";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import SetupProvider from "../../../components/modal/setup-provider.gjs";

export default class DiscourseChatIntegrationProviders extends Component {
  @service router;
  @service modal;
  @service dialog;
  @service siteSettings;
  @service toasts;

  isProviderActive = (providerName) => {
    return this.currentProvider === providerName;
  };

  #settingUp = false;

  constructor() {
    super(...arguments);
  }

  get currentProvider() {
    return this.router.currentRoute?.params?.provider;
  }

  // Sorted by popularity (number of customer sites using each provider)
  get allProviders() {
    const providers = (
      this.args.controller.model.disabled_providers || []
    ).concat(this.args.controller.model.enabled_providers || []);
    return providers;
  }

  get enabledProviders() {
    return this.args.controller.model.enabled_providers || [];
  }

  get disabledProviders() {
    return this.args.controller.model.disabled_providers || [];
  }

  get popularProviders() {
    return this.disabledProviders.slice(0, 4);
  }

  get otherProviders() {
    return this.disabledProviders.slice(4);
  }

  providerTitle(provider) {
    return i18n(`chat_integration.provider.${provider.name}.title`);
  }

  @action
  async configureProvider(provider, menu = null) {
    const disabledProvider =
      this.disabledProviders.find((p) => p.name === provider.name) ?? provider;

    await menu?.close();

    if (provider.additional_site_settings_required) {
      this.openProviderSetupModal(disabledProvider);
    } else if (this.siteSettings.admin_new_navigation) {
      await this.setupProvider(disabledProvider);
    } else {
      this.dialog.confirm({
        message: i18n("chat_integration.confirm_setup_provider", {
          provider: this.providerTitle(disabledProvider),
        }),
        didConfirm: () => this.setupProvider(disabledProvider),
      });
    }
  }

  async setupProvider(provider) {
    if (this.#settingUp) {
      return;
    }
    this.#settingUp = true;

    try {
      await ajax("/admin/plugins/discourse-chat-integration/setup-provider", {
        type: "POST",
        data: { provider: { name: provider.name } },
      });
      this.toasts.success({
        data: {
          message: i18n("chat_integration.setup_provider_modal.success", {
            provider: this.providerTitle(provider),
          }),
        },
        duration: "short",
      });
      await this.navigateToProvider(provider);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.#settingUp = false;
    }
  }

  @action
  async openProviderSetupModal(provider) {
    const closeData = await this.modal.show(SetupProvider, {
      model: {
        provider: Object.assign({}, provider, {
          title: this.providerTitle(provider),
        }),
      },
    });

    if (closeData?.setupCompleted) {
      await this.navigateToProvider(provider);
    }
  }

  @action
  async navigateToProvider(provider) {
    try {
      await this.router.refresh();
    } catch (error) {
      // the list redirects to the first provider, which aborts the refresh
      if (error?.name !== "TransitionAborted") {
        throw error;
      }
    }

    this.router.transitionTo(
      "adminPlugins.show.discourse-chat-integration-providers.show",
      provider.name
    );
  }

  <template>
    <DBreadcrumbsItem
      @label={{i18n "chat_integration.nav.providers"}}
      @path="/admin/plugins/discourse-chat-integration/providers"
    />

    <div class="admin-detail" id="admin-plugin-chat-integration">
      {{#if this.enabledProviders.length}}
        <div class="admin-nav-submenu">
          <ul class="nav nav-pills">
            {{#each this.enabledProviders as |provider|}}
              <DNavItem
                @currentWhen={{this.isProviderActive provider.name}}
                @label={{concat
                  "chat_integration.provider."
                  provider.name
                  ".title"
                }}
                @route="adminPlugins.show.discourse-chat-integration-providers.show"
                @routeParam={{provider.name}}
              />
            {{/each}}
          </ul>
          {{#if this.disabledProviders.length}}
            <DMenu
              class="btn-default btn-small"
              @icon="plus"
              @identifier="chat-integration-add-provider"
              @label={{i18n "chat_integration.add_provider"}}
            >
              <:content as |menu|>
                <DDropdownMenu as |dropdown|>
                  {{#each this.disabledProviders as |provider|}}
                    <dropdown.item>
                      <DButton
                        class={{dConcatClass
                          "btn-transparent"
                          "chat-integration-add-provider-button"
                          (concat "--" provider.name)
                        }}
                        @action={{fn this.configureProvider provider menu}}
                        @translatedLabel={{i18n
                          (concat
                            "chat_integration.provider." provider.name ".title"
                          )
                        }}
                      />
                    </dropdown.item>
                  {{/each}}
                </DDropdownMenu>
              </:content>
            </DMenu>
          {{/if}}
        </div>

        {{outlet}}
      {{else}}
        <AdminConfigAreaEmptyList
          class="discourse-chat-integration-providers-empty-list"
          @emptyLabel="chat_integration.empty_state.title"
        >
          <p>{{i18n "chat_integration.empty_state.body"}}</p>
          {{#if this.disabledProviders.length}}
            <div class="chat-integration-providers-list">
              {{#each this.popularProviders as |provider|}}
                <DButton
                  class={{dConcatClass
                    "btn-default"
                    "chat-integration-popular-provider-setup"
                    (concat "--" provider.name)
                  }}
                  @action={{fn this.configureProvider provider}}
                  @translatedLabel={{i18n
                    (concat "chat_integration.provider." provider.name ".title")
                  }}
                />
              {{/each}}
              {{#if this.otherProviders.length}}
                <DMenu
                  class="btn-default chat-integration-more-providers-setup"
                  @icon="ellipsis"
                  @identifier="chat-integration-more-providers"
                  @label={{i18n "chat_integration.more_providers"}}
                >
                  <:content as |menu|>
                    <DDropdownMenu as |dropdown|>
                      {{#each this.otherProviders as |provider|}}
                        <dropdown.item>
                          <DButton
                            class={{dConcatClass
                              "btn-transparent"
                              "chat-integration-more-providers-setup"
                              (concat "--" provider.name)
                            }}
                            @action={{fn this.configureProvider provider menu}}
                            @translatedLabel={{i18n
                              (concat
                                "chat_integration.provider."
                                provider.name
                                ".title"
                              )
                            }}
                          />
                        </dropdown.item>
                      {{/each}}
                    </DDropdownMenu>
                  </:content>
                </DMenu>
              {{/if}}
            </div>
          {{/if}}
        </AdminConfigAreaEmptyList>
      {{/if}}
    </div>
  </template>
}
