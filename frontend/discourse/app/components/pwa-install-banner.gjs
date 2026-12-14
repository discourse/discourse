import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import { modifier as modifierFn } from "ember-modifier";
import DiscourseLinkedText from "discourse/components/discourse-linked-text";
import DButton from "discourse/ui-kit/d-button";
import CapabilitiesService from "discourse/services/capabilities";
import CurrentUserService from "discourse/services/current-user";
import KeyValueStoreService from "discourse/services/key-value-store";
import SiteSettingsService from "discourse/services/site-settings";

const USER_DISMISSED_PROMPT_KEY = "dismissed-pwa-install-banner";

export default class PwaInstallBanner extends Component {
  @service(() => CapabilitiesService) capabilities;
  @service(() => CurrentUserService) currentUser;
  @service(() => KeyValueStoreService) keyValueStore;
  @service(() => SiteSettingsService) siteSettings;

  @tracked
  bannerDismissed =
    this.keyValueStore.get(USER_DISMISSED_PROMPT_KEY) === "true";

  /** @type {(Event & { prompt: () => unknown }) | null} */
  @tracked deferredInstallPromptEvent = null;

  registerInstallPromptListener = modifierFn(() => {
    const handler = (event) => {
      // Prevent Chrome 76+ from automatically showing the prompt
      event.preventDefault();
      // Stash the event so it can be triggered later
      this.deferredInstallPromptEvent = event;
    };

    window.addEventListener("beforeinstallprompt", handler);

    return () => {
      window.removeEventListener("beforeinstallprompt", handler);
    };
  });

  get showPWAInstallBanner() {
    return (
      this.capabilities.isAndroid &&
      this.currentUser?.trust_level > 0 &&
      this.deferredInstallPromptEvent && // Pass the browser engagement checks
      !window.matchMedia("(display-mode: standalone)").matches && // Not be in the installed PWA already
      !this.capabilities.isAppWebview && // not launched via official app
      !this.bannerDismissed // Have not a previously dismissed install banner
    );
  }

  @action
  turnOn() {
    this.dismiss();
    this.deferredInstallPromptEvent.prompt();
  }

  @action
  dismiss() {
    this.keyValueStore.set({ key: USER_DISMISSED_PROMPT_KEY, value: true });
    this.bannerDismissed = true;
  }

  <template>
    {{#if this.showPWAInstallBanner}}
      <div class="pwa-install-banner alert alert-info">
        <span>
          <DiscourseLinkedText
            @action={{this.turnOn}}
            @text="pwa.install_banner"
            @textParams={{hash title=this.siteSettings.title}}
          />
        </span>
        <DButton
          class="btn-transparent close"
          @action={{this.dismiss}}
          @icon="xmark"
          @title="banner.close"
        />
      </div>
    {{/if}}
  </template>
}
