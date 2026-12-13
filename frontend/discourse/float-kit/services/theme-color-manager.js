import Service from "@ember/service";
import { isValidHex, normalizeHex } from "discourse/lib/color-transformations";

export default class ThemeColorManager extends Service {
  themeColorMetaTag = null;
  underlyingThemeColor = null;
  themeColorDimmingOverlays = [];

  storeThemeColorMetaTag() {
    this.themeColorMetaTag = document.querySelector('meta[name="theme-color"]');

    if (!this.themeColorMetaTag) {
      const meta = document.createElement("meta");
      meta.name = "theme-color";
      meta.content = window.getComputedStyle(document.body).backgroundColor;
      document.head.appendChild(meta);
      this.themeColorMetaTag = meta;
    }
  }

  getAndStoreUnderlyingThemeColorAsRGBArray() {
    if (this.themeColorDimmingOverlays.length > 0) {
      return this.underlyingThemeColor;
    }

    if (!this.themeColorMetaTag) {
      this.storeThemeColorMetaTag();
    }

    const parsed = this.#parseColor(this.themeColorMetaTag.content);

    if (!parsed) {
      // eslint-disable-next-line no-console
      console.warn(
        "`themeColorDimming` prop ignored: Only `theme-color` meta tag with a value in `rgb()`, `rgba()`, or hexadecimal format is supported."
      );
    }

    this.underlyingThemeColor = parsed;
    return parsed;
  }

  updateUnderlyingThemeColor(color) {
    const parsed = this.#parseColor(color);
    if (!parsed) {
      throw new Error(
        "The color provided to `updateThemeColor` doesn't match `rgb()`, `rgba()`, or hexadecimal format."
      );
    }

    this.underlyingThemeColor = parsed;
    this.setActualThemeColor();
  }

  setActualThemeColor() {
    if (!this.themeColorMetaTag) {
      this.storeThemeColorMetaTag();
    }

    this.themeColorMetaTag.setAttribute(
      "content",
      this.#mixColors(this.underlyingThemeColor, this.themeColorDimmingOverlays)
    );
  }

  updateThemeColorDimmingOverlay(overlayData) {
    const entry = overlayData.color
      ? { ...overlayData, color: this.#parseRGB(overlayData.color) }
      : overlayData;

    const existing = this.themeColorDimmingOverlays.find(
      (o) => o.dimmingOverlayId === entry.dimmingOverlayId
    );

    if (existing) {
      Object.assign(existing, entry);
    } else {
      this.themeColorDimmingOverlays.push(entry);
    }

    this.setActualThemeColor();
    return existing ?? entry;
  }

  updateThemeColorDimmingOverlayAlphaValue(overlay, alpha) {
    overlay.alpha = alpha;
    this.setActualThemeColor();
  }

  removeThemeColorDimmingOverlay(dimmingOverlayId) {
    const overlay = this.themeColorDimmingOverlays.find(
      (o) => o.dimmingOverlayId === dimmingOverlayId
    );

    if (!overlay) {
      return;
    }

    overlay.abortRemoval = false;

    setTimeout(() => {
      if (overlay.abortRemoval) {
        return;
      }

      this.themeColorDimmingOverlays = this.themeColorDimmingOverlays.filter(
        (o) => o.dimmingOverlayId !== dimmingOverlayId
      );
      this.setActualThemeColor();

      if (this.themeColorDimmingOverlays.length === 0) {
        this.underlyingThemeColor = null;
        this.themeColorMetaTag = null;
      }
    }, 20);
  }

  #parseRGB(colorStr) {
    return (colorStr.startsWith("rgb(") || colorStr.startsWith("rgba(")) &&
      colorStr.endsWith(")")
      ? colorStr
          .substring(colorStr.indexOf("(") + 1, colorStr.indexOf(")"))
          .split(",")
          .slice(0, 3)
          .map(parseFloat)
      : null;
  }

  #parseColor(colorStr) {
    if (!colorStr) {
      return null;
    }

    if (!colorStr.startsWith("#")) {
      return this.#parseRGB(colorStr);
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

  #mixColors(baseColor, overlays) {
    const result = [...baseColor];
    for (const { alpha, color } of overlays) {
      for (let i = 0; i < 3; i++) {
        result[i] = (1 - alpha) * result[i] + alpha * color[i];
      }
    }
    return `rgb(${Math.round(result[0])},${Math.round(result[1])},${Math.round(result[2])})`;
  }
}
