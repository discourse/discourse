import { getInternalComponentManager } from "@glimmer/manager";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Service, { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";
import promiseWithResolvers from "discourse/lib/promise-with-resolvers";
import { waitForClosedKeyboard } from "discourse/lib/wait-for-keyboard";
import { CLOSE_INITIATED_BY_MODAL_SHOW } from "discourse/ui-kit/d-modal";

const LEGACY_OPTS = new Set([
  "admin",
  "templateName",
  "title",
  "titleTranslated",
  "modalClass",
  "titleAriaElementId",
  "panels",
]);

@disableImplicitInjections
export default class ModalService extends Service {
  @service site;
  @service capabilities;

  @tracked activeModal;
  @tracked opts = {};

  @tracked containerElement;

  /** @type {Element | null} */
  triggerElement = null;

  @action
  setContainerElement(element) {
    this.containerElement = element;
  }

  /**
   * Render a modal
   *
   * To keep a modal's code out of the bundle that loads up front, pass a function that imports
   * it, such as `() => import("./my-modal")`. The modal opens straight away and renders the
   * component once its code has loaded, with a loading state if that takes a moment.
   *
   * @param {Component | () => Promise<{ default: Component }>} modal - the component class for the modal, or a function that imports it
   * @param {Object} [options] - options
   * @param {string} [options.model] - An object which will be passed as the `@model` argument on the component
   *
   * @returns {Promise} A promise that resolves when the modal is closed, with any data passed to closeModal. It rejects if the modal's code fails to load.
   */
  async show(modal, opts) {
    const trigger = document.activeElement;

    this.close({ initiatedBy: CLOSE_INITIATED_BY_MODAL_SHOW });

    const loading = isLoader(modal)
      ? waitForPromise(modal().then((module) => module.default))
      : null;

    await waitForClosedKeyboard(this.site, this.capabilities);

    const {
      promise,
      resolve: resolveShowPromise,
      reject: rejectShowPromise,
    } = promiseWithResolvers();

    this.opts = opts ??= {};
    const activeModal = {
      component: loading ? null : modal,
      opts,
      resolveShowPromise,
    };
    this.activeModal = activeModal;
    this.triggerElement = trigger;

    loading?.then(
      (component) => {
        if (this.activeModal === activeModal) {
          this.activeModal = { ...activeModal, component };
        }
      },
      (error) => {
        if (this.activeModal?.resolveShowPromise === resolveShowPromise) {
          this.activeModal = null;
          this.opts = {};
          this.triggerElement = null;
        }
        rejectShowPromise(error);
      }
    );

    const unsupportedOpts = Object.keys(opts).filter((key) =>
      LEGACY_OPTS.has(key)
    );
    if (unsupportedOpts.length > 0) {
      throw new Error(
        `${unsupportedOpts.join(
          ", "
        )} are not supported in the component-based modal API. See https://meta.discourse.org/t/268057`
      );
    }

    return promise;
  }

  close(data) {
    this.activeModal?.resolveShowPromise?.(data);
    this.activeModal = null;
    this.opts = {};
    if (this.triggerElement?.isConnected) {
      this.triggerElement.focus();
    }
    this.triggerElement = null;
  }
}

// Component classes are functions too, so a loader is a function Glimmer can't render.
function isLoader(modal) {
  return (
    typeof modal === "function" && !getInternalComponentManager(modal, true)
  );
}
