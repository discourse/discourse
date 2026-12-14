import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import type Owner from "@ember/owner";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import type SheetLayerStore from "discourse/float-kit/services/sheet-layer-store";
import type SheetRegistry from "discourse/float-kit/services/sheet-registry";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import Controller from "./controller.js";
import outletAnimationModifier from "./outlet-animation-modifier.ts";
import type { OutletArgs, PresentationArgs } from "./types.ts";
import type View from "./view.gts";

type Role = "dialog" | "alertdialog" | "region" | null;
type ScheduledTask = ReturnType<typeof schedule> | null;

interface RootArgs extends PresentationArgs, Omit<OutletArgs, "sheet"> {
  /** Stack ID to join on presentation. */
  forComponent?: string | null;
  /** Initial detent for an uncontrolled sheet. */
  defaultActiveDetent?: number;
  /** Detent controlled by the caller. */
  activeDetent?: number;
  /** Called with the destination detent when travel starts. */
  onActiveDetentChange?: (detent: number) => void;
  /** Indicates whether the caller can remove this sheet. */
  onSafeToUnmountChange?: (safe: boolean) => void;
  /** Whether to prevent interaction outside the sheet. */
  inertOutside?: boolean;
  /** Accessibility role applied to the sheet view. */
  sheetRole?: Role;
  /** Fallback when sheetRole is omitted. */
  role?: Role;
}

export default class Root extends Component<{
  Element: HTMLDivElement;
  Args: RootArgs;
  Blocks: { default: [Controller] };
}> {
  @service declare sheetRegistry: SheetRegistry;
  @service declare sheetLayerStore: SheetLayerStore;
  @service declare sheetStackRegistry: SheetStackRegistry;

  @tracked sheet!: Controller;
  @tracked internalPresented = false;
  @tracked viewConfigurationProvider: View | null = null;
  syncPresented = modifier(
    (_element: HTMLDivElement, [presented]: [boolean | undefined]) => {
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
    }
  );
  syncConfiguration = modifier(
    (
      _element: HTMLDivElement,
      [sheet]: [Controller],
      options: Pick<
        RootArgs,
        | "defaultActiveDetent"
        | "activeDetent"
        | "onActiveDetentChange"
        | "onSafeToUnmountChange"
        | "role"
      >
    ) => {
      const configuration = { ...options };
      untrack(() => sheet.configure(configuration));
    }
  );
  syncViewConfiguration = modifier(
    (
      _element: HTMLDivElement,
      [sheet, provider]: [Controller, View | null]
    ) => {
      provider?.configureSheetController(sheet);
    }
  );
  remountView = modifier(
    (
      _element: HTMLDivElement,
      [sheet, shouldFlushView]: [Controller, boolean]
    ) => {
      if (!shouldFlushView || this.#flushingStateTask) {
        return;
      }

      this.#flushingStateTask = schedule("afterRender", () => {
        this.#flushingStateTask = null;

        if (
          !this.isDestroying &&
          sheet === this.sheet &&
          sheet.shouldFlushView
        ) {
          if (this.effectivePresented) {
            sheet.mount();
          } else {
            sheet.unmount();
          }
        }
      });
    }
  );
  registerRootElement = modifier(
    (element: HTMLDivElement, [sheet]: [Controller]) => {
      sheet.registerRootElement(element);

      return () => sheet.unregisterRootElement(element);
    }
  );
  syncComponentId = modifier(
    (_element: HTMLDivElement, [componentId]: [string | undefined]) => {
      this.#updateComponentIdRegistration(componentId);
    }
  );
  syncStackTarget = modifier(
    (_element: HTMLDivElement, [stackId]: [string | null | undefined]) => {
      this.#updateStackTarget(stackId);
    }
  );
  #lastPresented?: boolean;
  #flushingStateTask: ScheduledTask = null;
  #presentationTask: ScheduledTask = null;
  #pendingOpenSubscription: (() => void) | null = null;
  #reopenAfterClose = false;
  #registeredComponentId: string | null = null;
  #sheetLayerActive = false;
  #stackSyncTask: ScheduledTask = null;
  #cancelReparent: (() => void) | null = null;
  #stackTarget: string | null = null;

  constructor(owner: Owner, args: RootArgs) {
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

  registerViewConfigurationProvider(provider: View) {
    this.viewConfigurationProvider = provider;
  }

  unregisterViewConfigurationProvider(provider: View) {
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

  #updateComponentIdRegistration(componentId: string | null | undefined) {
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

  #updateStackTarget(stackId: string | null | undefined) {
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

  #reconcileStackTarget(stackTarget: string | null) {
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
    // TODO(typescript-pending): Controller currently infers rootComponent as null.
    (this.sheet as { rootComponent: Root | null }).rootComponent = this;
  }

  #registerAndOpenSheet(stackId: string | null) {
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
