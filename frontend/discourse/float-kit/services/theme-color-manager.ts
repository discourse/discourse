import Service from "@ember/service";
import { isValidHex, normalizeHex } from "discourse/lib/color-transformations";

type Overlay = {
  color: number[] | null;
  alpha: number;
  removal?: ReturnType<typeof setTimeout>;
};

/** Blends sheet backdrops into the page color displayed by the browser. */
export default class ThemeColorManager extends Service {
  #pageColor?: {
    meta: HTMLMetaElement;
    content: string | null;
    rgb: number[];
  };
  #overlays = new Map<string, Overlay>();

  willDestroy(): void {
    super.willDestroy();
    for (const overlay of this.#overlays.values()) {
      clearTimeout(overlay.removal);
    }
    this.#overlays.clear();
    this.#render();
  }

  /** Read the undimmed color once, before the first backdrop changes it. */
  getAndStoreUnderlyingThemeColorAsRGBArray(): number[] | null {
    if (this.#pageColor) {
      return this.#pageColor.rgb;
    }

    const meta = this.#findMeta();
    const content = meta?.content ?? null;
    const rgb = this.#parseColor(
      content ?? getComputedStyle(document.body).backgroundColor
    );
    if (!rgb) {
      // eslint-disable-next-line no-console
      console.warn(
        "`themeColorDimming` prop ignored: Only `theme-color` meta tag with a value in `rgb()`, `rgba()`, or hexadecimal format is supported."
      );
      return null;
    }

    this.#pageColor = { meta: meta ?? this.#createMeta(), content, rgb };
    return rgb;
  }

  /** Reapply active backdrops over a new page color. */
  updateUnderlyingThemeColor(color: string): void {
    const rgb = this.#parseColor(color);
    if (!rgb) {
      throw new Error(
        "The color provided to `updateThemeColor` doesn't match `rgb()`, `rgba()`, or hexadecimal format."
      );
    }

    this.#pageColor = {
      meta: this.#pageColor?.meta ?? this.#findMeta() ?? this.#createMeta(),
      content: color,
      rgb,
    };
    this.#render();
  }

  /** Update a backdrop in place so its position in the stack stays fixed. */
  updateThemeColorDimmingOverlay({
    dimmingOverlayId,
    color,
    alpha,
    abortRemoval,
  }: {
    dimmingOverlayId: string;
    color: string;
    alpha: number;
    /** Cancel a pending removal when reusing the same backdrop. */
    abortRemoval?: boolean;
  }): Overlay {
    const current = this.#overlays.get(dimmingOverlayId);
    if (abortRemoval) {
      clearTimeout(current?.removal);
    }
    const overlay = Object.assign(current ?? {}, {
      color: this.#parseColor(color),
      alpha,
    });
    this.#overlays.set(dimmingOverlayId, overlay);
    this.#render();
    return overlay;
  }

  /** Follow the opacity of a moving backdrop. */
  updateThemeColorDimmingOverlayAlphaValue(
    overlay: Overlay,
    alpha: number
  ): void {
    overlay.alpha = alpha;
    this.#render();
  }

  /** Allow a backdrop to register again in the same frame before removing it. */
  removeThemeColorDimmingOverlay(dimmingOverlayId: string): void {
    const overlay = this.#overlays.get(dimmingOverlayId);
    if (!overlay) {
      return;
    }

    clearTimeout(overlay.removal);
    overlay.removal = setTimeout(() => {
      this.#overlays.delete(dimmingOverlayId);
      this.#render();
    }, 20);
  }

  #findMeta() {
    return Array.from(
      document.querySelectorAll<HTMLMetaElement>('meta[name="theme-color"]')
    ).find((tag) => !tag.media || window.matchMedia(tag.media).matches);
  }

  #createMeta() {
    const meta = document.createElement("meta");
    meta.name = "theme-color";
    return document.head.appendChild(meta);
  }

  #render() {
    if (!this.#pageColor) {
      return;
    }

    const { meta, content, rgb } = this.#pageColor;
    if (!this.#overlays.size) {
      if (content === null) {
        meta.remove();
      } else {
        meta.content = content;
      }
      this.#pageColor = undefined;
      return;
    }

    const result = [...rgb];
    for (const { alpha, color } of this.#overlays.values()) {
      if (!color) {
        continue;
      }
      for (let i = 0; i < 3; i++) {
        result[i] = (1 - alpha) * result[i] + alpha * color[i];
      }
    }
    meta.content = `rgb(${result.map(Math.round).join(",")})`;
  }

  #parseColor(colorStr: string): number[] | null {
    if (!colorStr) {
      return null;
    }

    if (!colorStr.startsWith("#")) {
      const match = /^rgba?\((.*)\)$/.exec(colorStr);
      const channels = match?.[1].split(",").slice(0, 3).map(parseFloat);
      return channels?.length === 3 && channels.every(Number.isFinite)
        ? channels
        : null;
    }

    if (!isValidHex(colorStr)) {
      return null;
    }

    const hex = normalizeHex(colorStr);
    return [
      parseInt(hex.slice(0, 2), 16),
      parseInt(hex.slice(2, 4), 16),
      parseInt(hex.slice(4, 6), 16),
    ];
  }
}
