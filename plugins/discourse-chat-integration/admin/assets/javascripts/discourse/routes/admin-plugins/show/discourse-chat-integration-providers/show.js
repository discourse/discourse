import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import Group from "discourse/models/group";
import DiscourseRoute from "discourse/routes/discourse";

const PROVIDERS_ROUTE =
  "adminPlugins.show.discourse-chat-integration-providers";

export default class DiscourseChatIntegrationProvidersShow extends DiscourseRoute {
  @service appEvents;
  @service router;
  @service siteSettings;

  // A disabled provider's page has nothing to load (a refresh, a stale link).
  beforeModel(transition) {
    if (!this.siteSettings.admin_new_navigation) {
      return;
    }

    const { enabled_providers } = this.modelFor(PROVIDERS_ROUTE);
    const name = transition.to.params.provider;
    if (!enabled_providers.some((provider) => provider.id === name)) {
      this.router.replaceWith(`${PROVIDERS_ROUTE}.index`);
    }
  }

  async model(params) {
    const providers = this.modelFor(PROVIDERS_ROUTE);

    const [channels, groups] = await Promise.all([
      this.store.findAll("channel", { provider: params.provider }),
      Group.findAll(),
    ]);

    const provider = providers.enabled_providers.find(
      (item) => item.id === params.provider
    );

    const enabledFilters =
      getOwner(this).lookup("model:rule").possible_filters_id;

    channels.content.forEach((channel) => {
      channel.set(
        "rules",
        channel.rules
          .filter((rule) => enabledFilters.includes(rule.filter))
          .map((rule) => {
            rule = this.store.createRecord("rule", rule);
            rule.set("channel", channel);
            return rule;
          })
      );
    });

    return {
      channels,
      provider,
      providers,
      groups,
    };
  }

  serialize(model) {
    return { provider: model.provider.id };
  }

  setupController(controller, model) {
    super.setupController(controller, model);
    controller.initNewChannel();
  }

  activate() {
    super.activate(...arguments);
    this.appEvents.on("site-settings:saved", this, this.onSettingsSaved);
  }

  deactivate() {
    super.deactivate(...arguments);
    this.appEvents.off("site-settings:saved", this, this.onSettingsSaved);
  }

  // Switching the provider off on its page leaves it for the providers list.
  onSettingsSaved(values) {
    const { enabled_setting } = this.currentModel?.provider ?? {};
    if (enabled_setting && values[enabled_setting] === "false") {
      this.router.refresh(PROVIDERS_ROUTE);
    }
  }

  @action
  refreshProvider() {
    this.refresh();
  }
}
