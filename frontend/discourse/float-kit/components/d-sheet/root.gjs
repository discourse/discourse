import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import Controller from "./controller.js";
import outletAnimationModifier from "./outlet-animation-modifier.js";

export default class Root extends Component {
  @service sheetRegistry;
  @service sheetLayerStore;
  @service sheetStackRegistry;

  @tracked sheet;
  @tracked internalPresented = false;
  @tracked viewConfigurationProvider = null;
  syncPresented = modifier((_element, [presented]) => {
    if (presented === this.#lastPresented) {
      return;
    }

    this.#cancelPresentationTask();
    const previous = this.#lastPresented;
    this.#lastPresented = presented;

    this.#presentationTask = schedule("afterRender", () => {
      this.#presentationTask = null;

      if (this.isDestroying) {
        return;
      }

      if (presented) {
        this.openSheet();
      } else if (previous !== undefined) {
        this.#cleanupPendingOpen();
        this.#reopenAfterClose = false;
        this.sheet.close();
      }
    });
  });
  syncConfiguration = modifier((_element, [sheet], options) => {
    const configuration = { ...options };
    untrack(() => sheet.configure(configuration));
  });
  syncViewConfiguration = modifier((_element, [sheet, provider]) => {
    provider?.configureSheetController(sheet);
  });
  remountView = modifier((_element, [sheet, shouldFlushView]) => {
    if (!shouldFlushView || this.#flushingStateTask) {
      return;
    }

    this.#flushingStateTask = schedule("afterRender", () => {
      this.#flushingStateTask = null;

      if (!this.isDestroying && sheet === this.sheet && sheet.shouldFlushView) {
        if (this.effectivePresented) {
          sheet.mount();
        } else {
          sheet.unmount();
        }
      }
    });
  });
  registerRootElement = modifier((element, [sheet]) => {
    sheet.registerRootElement(element);

    return () => sheet.unregisterRootElement(element);
  });
  syncComponentId = modifier((_element, [componentId]) => {
    this.#updateComponentIdRegistration(componentId);
  });
  syncStackTarget = modifier((_element, [stackId]) => {
    this.#updateStackTarget(stackId);
  });
  #lastPresented;
  #flushingStateTask = null;
  #presentationTask = null;
  #pendingOpenSubscription = null;
  #reopenAfterClose = false;
  #registeredComponentId = null;
  #sheetLayerActive = false;
  #stackSyncTask = null;
  #cancelReparent = null;
  #stackTarget = null;

  constructor(owner, args) {
    super(owner, args);

    this.#stackTarget = this.stackId;
    this.#createController();

    if (!this.isControlled && this.args.defaultPresented) {
      this.internalPresented = true;
    }

    this.#updateComponentIdRegistration(this.args.componentId);

    registerDestructor(this, () => {
      this.#cancelFlushingStateTask();
      this.#cancelPresentationTask();
      this.#cancelStackSyncTask();
      this.#cleanupPendingOpen();
      this.#updateComponentIdRegistration(null);
      this.#cleanupCurrentSheet();
    });
  }

  get isControlled() {
    return (
      this.args.presented !== undefined &&
      this.args.onPresentedChange !== undefined
    );
  }

  get effectivePresented() {
    return this.isControlled ? this.args.presented : this.internalPresented;
  }

  get sheetRole() {
    return this.args.sheetRole !== undefined
      ? this.args.sheetRole
      : this.args.role;
  }

  get stackId() {
    return this.args.forComponent ?? null;
  }

  registerViewConfigurationProvider(provider) {
    this.viewConfigurationProvider = provider;
  }

  unregisterViewConfigurationProvider(provider) {
    if (this.viewConfigurationProvider === provider) {
      this.viewConfigurationProvider = null;
    }
  }

  @action
  present() {
    if (this.isControlled) {
      this.args.onPresentedChange?.(true);
    } else {
      this.internalPresented = true;
    }
  }

  @action
  dismiss() {
    if (this.isControlled) {
      this.args.onPresentedChange?.(false);
    } else {
      this.internalPresented = false;
    }
  }

  deactivateSheetLayer(focusOnDismiss = false) {
    if (!this.#sheetLayerActive) {
      return;
    }

    this.sheetRegistry.unregister(this.sheet);
    this.#sheetLayerActive = false;

    if (focusOnDismiss) {
      this.sheetLayerStore.flushInertOutside();
      this.sheet.executeAutoFocusOnDismiss();
    }
  }

  @action
  openSheet() {
    this.#cleanupPendingOpen();
    if (this.sheet.isClosing) {
      this.#reopenAfterClose = true;
      return;
    }
    if (!this.sheet.isClosed) {
      return;
    }

    const stackId = this.stackId;
    const open = () => {
      this.#pendingOpenSubscription = null;
      if (this.isDestroying || !this.effectivePresented) {
        return;
      }
      if (this.stackId !== stackId) {
        this.openSheet();
        return;
      }
      this.#registerAndOpenSheet(stackId);
    };
    this.#pendingOpenSubscription = this.sheetStackRegistry.whenReady(
      stackId,
      open
    );
  }

  handleSheetSettled() {
    this.#scheduleStackTargetSync();
  }

  handleSheetDismissed() {
    this.#cancelStackSyncTask();
    if (!this.#reopenAfterClose) {
      return;
    }

    const sheet = this.sheet;
    queueMicrotask(() => {
      if (
        this.isDestroying ||
        this.sheet !== sheet ||
        !sheet.isClosedPending ||
        !this.#reopenAfterClose
      ) {
        return;
      }
      if (sheet.stackId !== this.stackId) {
        sheet.unmount();
      } else {
        this.#reopenAfterClose = false;
        this.openSheet();
      }
    });
  }

  @action
  handleSheetClosed() {
    const shouldReopen = this.#reopenAfterClose;
    this.#reopenAfterClose = false;

    this.#cleanupCurrentSheet(true);
    this.#createController();

    if (shouldReopen) {
      this.openSheet();
    } else if (!this.isControlled && !this.#pendingOpenSubscription) {
      this.internalPresented = false;
    }

    this.args.onClosed?.();
  }

  #updateComponentIdRegistration(componentId) {
    const nextComponentId = componentId || null;

    if (nextComponentId === this.#registeredComponentId) {
      return;
    }

    if (this.#registeredComponentId) {
      this.sheetLayerStore.unregisterRoot(this.#registeredComponentId, this);
    }

    this.#registeredComponentId = nextComponentId;

    if (nextComponentId) {
      this.sheetLayerStore.registerRoot(nextComponentId, this);
    }
  }

  #cancelPresentationTask() {
    if (this.#presentationTask) {
      cancel(this.#presentationTask);
      this.#presentationTask = null;
    }
  }

  #cancelFlushingStateTask() {
    if (this.#flushingStateTask) {
      cancel(this.#flushingStateTask);
      this.#flushingStateTask = null;
    }
  }

  #cancelStackSyncTask() {
    this.#cancelReparent?.();
    this.#cancelReparent = null;

    if (this.#stackSyncTask) {
      cancel(this.#stackSyncTask);
      this.#stackSyncTask = null;
    }
  }

  #updateStackTarget(stackId) {
    const nextStackTarget = stackId || null;

    if (nextStackTarget === this.#stackTarget) {
      return;
    }

    this.#stackTarget = nextStackTarget;
    this.#scheduleStackTargetSync();
  }

  #scheduleStackTargetSync() {
    this.#cancelStackSyncTask();

    const stackTarget = this.#stackTarget;
    if (!stackTarget && !this.sheet.stackId && !this.#pendingOpenSubscription) {
      return;
    }

    this.#stackSyncTask = schedule("afterRender", () => {
      this.#stackSyncTask = null;

      if (
        this.isDestroying ||
        stackTarget !== this.#stackTarget ||
        stackTarget !== this.stackId
      ) {
        return;
      }

      this.#reconcileStackTarget(stackTarget);
    });
  }

  #reconcileStackTarget(stackTarget) {
    if (this.#pendingOpenSubscription) {
      this.#cleanupPendingOpen();

      if (this.effectivePresented) {
        this.openSheet();
      }
      return;
    }

    if (
      this.sheet.stackId === stackTarget ||
      !this.sheet.isOpen ||
      this.sheet.isStepping
    ) {
      return;
    }

    const sheet = this.sheet;
    if (!stackTarget) {
      this.sheetStackRegistry.unregisterSheetFromStack(sheet);
      return;
    }

    this.#cancelReparent = this.sheetStackRegistry.whenReady(
      stackTarget,
      () => {
        this.#cancelReparent = null;
        if (
          sheet === this.sheet &&
          sheet.isOpen &&
          !sheet.isStepping &&
          this.stackId === stackTarget
        ) {
          this.sheetStackRegistry.reparentSheet(stackTarget, sheet);
        }
      }
    );
  }

  #cleanupCurrentSheet(focusOnDismiss = false) {
    this.deactivateSheetLayer(focusOnDismiss);

    this.sheet.cleanup();
  }

  #activateSheetLayer() {
    if (this.#sheetLayerActive) {
      return;
    }

    this.sheetRegistry.register(this.sheet);
    this.#sheetLayerActive = true;
  }

  #cleanupPendingOpen() {
    if (this.#pendingOpenSubscription) {
      this.#pendingOpenSubscription();
      this.#pendingOpenSubscription = null;
    }
  }

  #createController() {
    this.sheet = new Controller();
    this.sheet.id = guidFor(this);

    this.sheet.configure({
      defaultActiveDetent: this.args.defaultActiveDetent,
      activeDetent: this.args.activeDetent,
      onActiveDetentChange: this.args.onActiveDetentChange,
      onSafeToUnmountChange: this.args.onSafeToUnmountChange,
      role: this.sheetRole,
      inertOutside: this.args.inertOutside,
      sheetStackRegistry: this.sheetStackRegistry,
      sheetRegistry: this.sheetRegistry,
    });
    this.sheet.rootComponent = this;
  }

  #registerAndOpenSheet(stackId) {
    this.#activateSheetLayer();

    if (this.sheet.stackId && this.sheet.stackId !== stackId) {
      this.sheetStackRegistry.unregisterSheetFromStack(this.sheet);
    }
    if (stackId && !this.sheet.stackId) {
      this.sheetStackRegistry.registerSheetWithStack(stackId, this.sheet);
    }

    this.sheet.open();
  }

  <template>
    <div
      ...attributes
      {{this.syncPresented this.effectivePresented}}
      {{this.syncComponentId @componentId}}
      {{this.syncStackTarget @forComponent}}
      {{this.syncConfiguration
        this.sheet
        defaultActiveDetent=@defaultActiveDetent
        activeDetent=@activeDetent
        onActiveDetentChange=@onActiveDetentChange
        onSafeToUnmountChange=@onSafeToUnmountChange
        role=this.sheetRole
      }}
      {{this.syncViewConfiguration this.sheet this.viewConfigurationProvider}}
      {{this.remountView this.sheet this.sheet.shouldFlushView}}
      {{this.registerRootElement this.sheet}}
      {{outletAnimationModifier this.sheet @travelAnimation @stackingAnimation}}
      {{mergeSheetAttributes
        "outlet"
        "root"
        (if this.sheet.isStackAnimating "animating")
      }}
    >
      {{yield this.sheet}}
    </div>
  </template>
}
