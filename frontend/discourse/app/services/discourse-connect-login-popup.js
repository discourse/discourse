import Service, { service } from "@ember/service";
import AuthPopup from "discourse/lib/auth-popup";
import cookie from "discourse/lib/cookie";
import EmbedMode from "discourse/lib/embed-mode";
import getURL from "discourse/lib/get-url";
import { isValidDestinationUrl } from "discourse/lib/utilities";

export const SCROLL_KEY = "discourse:connect-popup:scroll";

export default class DiscourseConnectLoginPopup extends Service {
  @service capabilities;
  @service currentUser;
  @service router;
  @service site;
  @service siteSettings;

  #popup = new AuthPopup();
  #redirectPending = false;

  willDestroy() {
    super.willDestroy(...arguments);
    this.#popup.stop();
  }

  get isEligible() {
    const path = window.location.pathname;
    return (
      this.siteSettings.enable_discourse_connect &&
      this.siteSettings.discourse_connect_login_popup &&
      !this.siteSettings.login_required &&
      !this.currentUser &&
      !EmbedMode.enabled &&
      !this.capabilities.isAppWebview &&
      !(this.site.isReadOnly && !this.site.isStaffWritesOnly) &&
      !document.getElementById("data-authentication") &&
      !cookie("destination_url") &&
      !path.startsWith(getURL("/invites")) &&
      !new URLSearchParams(window.location.search).has("redirect") &&
      (path === getURL("/") || isValidDestinationUrl(path))
    );
  }

  // prepare saves an existing anonymous action, but only after opening the
  // window synchronously while the browser still has user activation.
  start(prepare) {
    if (!this.isEligible || !navigator.userActivation?.isActive) {
      return false;
    }
    if (this.#redirectPending || this.#popup.focus()) {
      return true;
    }

    const returnURL = new URL(getURL("/"), window.location.origin);
    returnURL.searchParams.set("embed_signin_callback", "1");
    const url = getURL(
      `/session/sso?return_path=${encodeURIComponent(returnURL.pathname + returnURL.search)}`
    );
    const width = Math.min(600, window.screen.availWidth);
    const height = Math.min(750, window.screen.availHeight);
    const left = Math.max(0, window.screenX + (window.outerWidth - width) / 2);
    const top = Math.max(0, window.screenY + (window.outerHeight - height) / 2);
    const opened = this.#popup.open("about:blank", {
      features: `popup=yes,width=${width},height=${height},left=${left},top=${top}`,
      onSuccess: () => this._reload(),
      cancelOnReturn: true,
      closeOnTimeout: false,
    });
    if (!opened && !prepare) {
      return false;
    }

    if (opened) {
      this.#popup.navigate(url, prepare);
    } else {
      this.#redirectPending = true;
      Promise.resolve()
        .then(prepare)
        .then(() => {
          const transition = this.router.transitionTo("login");
          transition.wantsTo = true;
        })
        .finally(() => {
          this.#redirectPending = false;
        });
    }
    return true;
  }

  _reload() {
    try {
      sessionStorage.setItem(
        SCROLL_KEY,
        JSON.stringify({
          url: window.location.href,
          x: window.scrollX,
          y: window.scrollY,
          at: Date.now(),
        })
      );
    } catch {}
    window.location.reload();
  }
}
