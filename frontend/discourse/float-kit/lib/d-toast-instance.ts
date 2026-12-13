import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Owner, { setOwner } from "@ember/owner";
import { service } from "@ember/service";
import { TOAST, type ToastOptions } from "discourse/float-kit/lib/constants";
import type ToastsService from "discourse/float-kit/services/toasts";
import deprecated from "discourse/lib/deprecated";
import type Site from "discourse/models/site";
import dUniqueId from "discourse/ui-kit/helpers/d-unique-id";

/**
 * The instance backing a single toast: its merged options and a stable id used
 * to track and dismiss it. Unlike a menu or tooltip a toast has no trigger — it
 * is shown imperatively through the `toasts` service — so this does not extend
 * `FloatKitInstance`.
 */
export default class DToastInstance {
  @service declare site: Site;
  @service declare toasts: ToastsService;

  @tracked dismissed = false;
  @tracked height = 0;

  stackOrder = 0;
  options: ToastOptions;
  id = dUniqueId();

  constructor(owner: Owner, options: Partial<ToastOptions> = {}) {
    setOwner(this, owner);
    this.options = { ...TOAST.options, ...options };
  }

  /** The auto-close delay in milliseconds. */
  get duration(): number {
    const { duration } = this.options;

    if (typeof duration === "number" && Number.isInteger(duration)) {
      deprecated(
        "Using an integer for the duration property of the d-toast component is deprecated. Use `short`, `long` or `extra-long` instead.",
        { id: "float-kit.d-toast.duration" }
      );

      return duration;
    }

    if (duration === "extra-long") {
      return 15000;
    }

    return duration === "long" ? 5000 : 3000;
  }

  get isValidForView() {
    return this.options.views.includes(
      this.site.desktopView ? "desktop" : "mobile"
    );
  }

  @action
  close() {
    this.toasts.close(this);
  }
}
