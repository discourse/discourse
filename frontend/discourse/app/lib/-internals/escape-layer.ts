import { registerDestructor } from "@ember/destroyable";

const layers: EscapeLayer[] = [];
let eventLayers = new WeakMap<KeyboardEvent, EscapeLayer | undefined>();
let eventModalLayers = new WeakMap<KeyboardEvent, EscapeLayer | undefined>();

/**
 * Shares open order without moving keyboard listeners. Construct before rendering
 * children: element modifiers install child-first, reversing nested layer order.
 */
export default class EscapeLayer {
  /**
   * The newest active layer for this key press, among the layers `include` accepts.
   *
   * A real key press runs microtasks between listeners, so the top layer can close and
   * unmount before a lower layer's listener checks this same key. The answer is kept per
   * event so that the lower layer does not take the key too.
   */
  static #topFor(
    cache: WeakMap<KeyboardEvent, EscapeLayer | undefined>,
    event: KeyboardEvent,
    include: (layer: EscapeLayer) => boolean
  ) {
    if (!cache.has(event)) {
      let top: EscapeLayer | undefined;
      for (const layer of layers) {
        if (include(layer) && layer.#isActive()) {
          top = layer;
        }
      }
      cache.set(event, top);
    }

    return cache.get(event);
  }

  #isActive: () => boolean;
  #isModal: boolean;

  /**
   * @param owner - The destroyable whose teardown removes the layer.
   * @param isActive - Whether the layer takes part right now; an inactive layer is skipped.
   * @param options - Set `modal` for a modal layer, which `isTopModal` counts.
   */
  constructor(
    owner: object,
    isActive: () => boolean = () => true,
    options: { modal?: boolean } = {}
  ) {
    this.#isActive = isActive;
    this.#isModal = options.modal ?? false;
    layers.push(this);
    registerDestructor(owner, () => this.destroy());
  }

  destroy() {
    const index = layers.indexOf(this);
    if (index !== -1) {
      layers.splice(index, 1);
    }
  }

  isTop(event: KeyboardEvent) {
    return EscapeLayer.#topFor(eventLayers, event, () => true) === this;
  }

  /** Like `isTop`, but popups and tooltips above the newest modal do not count. */
  isTopModal(event: KeyboardEvent) {
    return (
      EscapeLayer.#topFor(
        eventModalLayers,
        event,
        (layer) => layer.#isModal
      ) === this
    );
  }
}

/** Test-only: clears registrations and event ownership between tests. */
export function resetEscapeLayersForTesting() {
  layers.length = 0;
  eventLayers = new WeakMap();
  eventModalLayers = new WeakMap();
}
