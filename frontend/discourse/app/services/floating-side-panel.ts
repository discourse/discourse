import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import type RouterService from "@ember/routing/router-service";
import Service, { service } from "@ember/service";
import type { ComponentLike } from "@glint/template";

type PanelComponent = ComponentLike<{
  Args: { closePanel: () => void; model: unknown };
}>;

/**
 * Opens a component that renders a `DFloatingSidePanel`, from anywhere in the app.
 *
 * One panel is open at a time. It stays open while the user moves around within
 * a topic, and closes when they go to another page.
 */
export default class FloatingSidePanelService extends Service {
  @service declare router: RouterService;

  @tracked
  activePanel: {
    component: PanelComponent;
    model: unknown;
    close: () => void;
  } | null = null;

  #openedOn?: string;

  constructor(...args: ConstructorParameters<typeof Service>) {
    super(...args);
    this.router.on("routeDidChange", this.closeOnLeave);
  }

  willDestroy() {
    super.willDestroy();
    this.router.off("routeDidChange", this.closeOnLeave);
  }

  // Scrolling a topic changes its URL, so a topic is identified by its id.
  get #currentPage() {
    const topic = this.router.currentRoute?.find(
      ({ name }) => name === "topic"
    );

    return topic
      ? `topic/${topic.params?.id}`
      : this.router.currentURL?.split(/[?#]/)[0];
  }

  /**
   * Opens a panel, replacing the one that is open.
   *
   * @param component - renders the `DFloatingSidePanel`. It receives `@model`,
   *   and `@closePanel` to pass on as the panel's `@onClose`.
   * @param options - `model` is passed to the component as `@model`.
   */
  show(component: PanelComponent, { model }: { model?: unknown } = {}) {
    const panel = {
      component,
      model,
      // A replaced panel can still be finishing its own close.
      close: () => {
        if (this.activePanel === panel) {
          this.close();
        }
      },
    };

    this.#openedOn = this.#currentPage;
    this.activePanel = panel;
  }

  /** Closes the open panel, if there is one. */
  @action
  close() {
    this.activePanel = null;
  }

  @action
  closeOnLeave() {
    if (this.activePanel && this.#currentPage !== this.#openedOn) {
      this.close();
    }
  }
}
