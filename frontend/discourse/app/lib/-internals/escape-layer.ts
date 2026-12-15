import { registerDestructor } from "@ember/destroyable";

const layers: EscapeLayer[] = [];
let eventLayers = new WeakMap<KeyboardEvent, EscapeLayer | undefined>();

/**
 * Shares open order without moving keyboard listeners. Construct before rendering
 * children: element modifiers install child-first, reversing nested layer order.
 */
export default class EscapeLayer {
  #isActive: () => boolean;

  /**
   * @param owner - The destroyable whose teardown removes the layer.
   * @param isActive - Whether the layer takes part right now; an inactive layer is skipped.
   */
  constructor(owner: object, isActive: () => boolean = () => true) {
    this.#isActive = isActive;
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
    // A real key press runs microtasks between listeners, so the top layer can close and
    // unmount before a lower layer's listener checks this same key.
    if (!eventLayers.has(event)) {
      let top: EscapeLayer | undefined;
      for (const layer of layers) {
        if (layer.#isActive()) {
          top = layer;
        }
      }
      eventLayers.set(event, top);
    }

    return eventLayers.get(event) === this;
  }
}

/** Test-only: clears registrations and event ownership between tests. */
export function resetEscapeLayersForTesting() {
  layers.length = 0;
  eventLayers = new WeakMap();
}
