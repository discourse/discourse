import Service from "@ember/service";
import { isValidHex, normalizeHex } from "discourse/lib/color-transformations";

type Overlay = {
  color: number[] | null;
  alpha: number;
  removal?: ReturnType<typeof setTimeout>;
};

/** Blends sheet backdrops into the page color displayed by the browser. */
export default class ThemeColorManager extends Service {
  #meta?: HTMLMetaElement;
  #underlyingColor: number[] | null = null;
  #overlays = new Map<string, Overlay>();

  willDestroy(): void {
    super.willDestroy();
    for (const overlay of this.#overlays.values()) {
      clearTimeout(overlay.removal);
    }
    if (this.#overlays.size) {
      this.#overlays.clear();
      this.#render();
    }
  }

  /** Read the undimmed color once, before the first backdrop changes it. */
  getAndStoreUnderlyingThemeColorAsRGBArray(): number[] | null {
    if (this.#overlays.size) {
      return this.#underlyingColor;
    }

    const parsed = this.#parseColor(this.#ensureThemeColorMeta().content);
    if (!parsed) {
      // eslint-disable-next-line no-console
      console.warn(
        "`themeColorDimming` prop ignored: Only `theme-color` meta tag with a value in `rgb()`, `rgba()`, or hexadecimal format is supported."
      );
    }

    this.#underlyingColor = parsed;
    return parsed;
  }

  /** Reapply active backdrops over a new page color. */
  updateUnderlyingThemeColor(color: string): void {
    const parsed = this.#parseColor(color);
    if (!parsed) {
      throw new Error(
        "The color provided to `updateThemeColor` doesn't match `rgb()`, `rgba()`, or hexadecimal format."
      );
    }

    this.#underlyingColor = parsed;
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
      if (!this.#overlays.size) {
        this.#underlyingColor = null;
        this.#meta = undefined;
      }
    }, 20);
  }

  #ensureThemeColorMeta() {
    this.#meta ??= Array.from(
      document.querySelectorAll<HTMLMetaElement>('meta[name="theme-color"]')
    ).find((tag) => !tag.media || window.matchMedia(tag.media).matches);
    if (!this.#meta) {
      this.#meta = document.createElement("meta");
      this.#meta.name = "theme-color";
      this.#meta.content = getComputedStyle(document.body).backgroundColor;
      document.head.appendChild(this.#meta);
    }
    return this.#meta;
  }

  #render() {
    if (!this.#underlyingColor) {
      return;
    }

    const result = [...this.#underlyingColor];
    for (const { alpha, color } of this.#overlays.values()) {
      if (!color) {
        continue;
      }
      for (let i = 0; i < 3; i++) {
        result[i] = (1 - alpha) * result[i] + alpha * color[i];
      }
    }
    this.#ensureThemeColorMeta().content = `rgb(${result.map(Math.round).join(",")})`;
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
