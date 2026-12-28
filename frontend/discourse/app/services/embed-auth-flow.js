import Service, { service } from "@ember/service";
import EmbedAuthFlowModal from "discourse/components/modal/embed-auth-flow";
import { ajax } from "discourse/lib/ajax";
import AuthPopup from "discourse/lib/auth-popup";
import EmbedMode from "discourse/lib/embed-mode";
import getURL from "discourse/lib/get-url";

export default class EmbedAuthFlow extends Service {
  @service modal;
  @service siteSettings;

  #authPopup = new AuthPopup();

  willDestroy() {
    super.willDestroy(...arguments);
    this._stopPolling();
  }

  get isActive() {
    // The flow assumes the iframe can receive its cookies after popup
    // sign-in — true when the embed is same-site to the host page (any
    // SameSite setting) or when SameSite=None is configured for cross-site
    // embeds. Validating that at runtime would need the Public Suffix List;
    // we trust the admin to enable this only on a compatible deployment.
    return EmbedMode.enabled && this.siteSettings.embed_full_app_signin_flow;
  }

  get _supportsStorageAccess() {
    return (
      typeof document.hasStorageAccess === "function" &&
      typeof document.requestStorageAccess === "function"
    );
  }

  get _siteName() {
    return this.siteSettings.title;
  }

  async requestAccess({ intent = "login" } = {}) {
    if (!this.isActive) {
      return false;
    }

    // hasStorageAccess() is the browser-agnostic signal for cookie
    // partitioning — returns true on same-site embeds (and same-origin
    // iframes) where nothing's blocked, false when the iframe's cookie jar
    // is partitioned (Safari ITP, Firefox Total Cookie Protection, Chrome
    // 3p cookie phaseout). When partitioned we bridge via Storage Access
    // so the iframe's post-signin polling can see the popup's cookies.
    if (!this._supportsStorageAccess) {
      // Old browser with no API to bridge — fall back to a top-level login
      // tab so the user isn't dead-ended inside the iframe.
      this._openLegacyLoginTab(intent);
      return true;
    }

    let hasAccess;
    try {
      hasAccess = await document.hasStorageAccess();
    } catch {
      hasAccess = false;
    }

    if (!hasAccess) {
      this._promptForStorageAccess(intent);
      return true;
    }

    // We have access — if the user is already signed in to Discourse in
    // another tab, the iframe was just missing the cookie due to
    // partitioning. Reloading is enough; no popup needed.
    if (await this._isUserSignedIn()) {
      this._reload();
      return true;
    }

    this._promptForSignin(intent);
    return true;
  }

  _promptForStorageAccess(intent) {
    this.modal.show(EmbedAuthFlowModal, {
      model: {
        kind: "storage-access",
        siteName: this._siteName,
        // Runs synchronously inside the button's click handler so user
        // activation is valid for requestStorageAccess().
        onConfirm: () => {
          document
            .requestStorageAccess()
            .then(() => {
              // Re-run requestAccess so the unified post-access path runs
              // — including the already-signed-in check, which otherwise
              // sends the user through an unnecessary popup that just
              // bounces back to the homepage.
              this.requestAccess({ intent });
            })
            .catch(() => {
              // Storage access was denied; the iframe cannot access the
              // session even after a sign-in popup, so chaining one would
              // dead-end. The user can retry their original action to be
              // re-prompted.
            });
        },
      },
    });
  }

  async _isUserSignedIn() {
    try {
      await ajax("/session/current.json");
      return true;
    } catch {
      return false;
    }
  }

  _reload() {
    window.location.reload();
  }

  _promptForSignin(intent) {
    this.modal.show(EmbedAuthFlowModal, {
      model: {
        kind: "signin",
        siteName: this._siteName,
        // Runs synchronously inside the button's click handler so the popup
        // is not blocked.
        onConfirm: () => {
          this._openSigninPopup(intent);
        },
        onCancel: () => {
          this._stopPolling();
        },
      },
    });
  }

  _openLegacyLoginTab(intent) {
    const path = intent === "signup" ? "/signup" : "/login";
    window.open(getURL(path), "_blank");
  }

  _openSigninPopup(intent) {
    const path = intent === "signup" ? "/signup" : "/login";
    const url = new URL(getURL(path), window.location.origin);
    url.searchParams.set("embed_signin_callback", "1");

    if (
      this.#authPopup.open(url.toString(), {
        onSuccess: () => this._handleSigninSuccess(),
        onTimeout: () => this._giveUpWaiting(),
      })
    ) {
      this.#authPopup.startPolling();
    }
  }

  _stopPolling() {
    this.#authPopup.stop();
  }

  _giveUpWaiting() {
    this._stopPolling();
    this.modal.close();
  }

  _handleSigninSuccess() {
    this._stopPolling();
    this._reload();
  }
}
