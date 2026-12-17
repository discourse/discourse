import Service, { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";

@disableImplicitInjections
export default class CommandCenter extends Service {
  @service composer;
  @service currentUser;
  @service modal;
  @service siteSettings;

  #modalComponent = null;
  #opening = false;
  #runtimePromise = null;

  // Spike: the `admin_new_navigation` upcoming change moves admin search into
  // the command center, so it's on for the staff who get the new navigation.
  get enabled() {
    const turnedOn =
      this.siteSettings.enable_command_center ||
      (this.siteSettings.admin_new_navigation && this.currentUser?.staff);

    return Boolean(
      turnedOn && (this.currentUser || !this.siteSettings.login_required)
    );
  }

  get isOpen() {
    return (
      Boolean(this.#modalComponent) &&
      this.modal.activeModal?.component === this.#modalComponent
    );
  }

  loadRuntime() {
    if (!this.#runtimePromise) {
      this.#runtimePromise = waitForPromise(
        import(
          /* dynamicChunkName: "command-center" */ "discourse/static/command-center/runtime"
        )
      ).catch((error) => {
        this.#runtimePromise = null;
        throw error;
      });
    }

    return this.#runtimePromise;
  }

  async open({ scope = null, initialQuery = "" } = {}) {
    if (!this.enabled || this.#opening) {
      return null;
    }

    const composerToolbarEvent = this.composer.model?.viewOpenOrFullscreen
      ? this.composer.createToolbarEvent()
      : null;

    this.#opening = true;
    try {
      const runtime = await this.loadRuntime();
      this.#modalComponent = runtime.CommandCenterModal;
      return this.modal.show(runtime.CommandCenterModal, {
        model: {
          initialScope: scope,
          initialQuery,
          composerToolbarEvent,
        },
      });
    } finally {
      this.#opening = false;
    }
  }

  close() {
    if (this.isOpen) {
      return this.modal.close();
    }
  }

  toggle(opts) {
    return this.isOpen ? this.close() : this.open(opts);
  }
}
