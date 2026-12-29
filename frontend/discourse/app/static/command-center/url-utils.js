import getURL from "discourse/lib/get-url";

// Reject ASCII C0 control characters and DEL so injected newlines/tabs cannot bypass scheme checks.

const CONTROL_CHAR_REGEX = /[\u0000-\u001f\u007f]/;
const HEX_COLOR_REGEX = /^#?([A-Fa-f0-9]{6}|[A-Fa-f0-9]{3})$/;

/**
 * Validates and normalizes a command destination URL, permitting only safe site-relative
 * paths and HTTP(S) URLs.
 *
 * @param {unknown} rawUrl
 * @returns {string | null}
 */
export function sanitizeCommandUrl(rawUrl) {
  if (typeof rawUrl !== "string") {
    return null;
  }

  const trimmed = rawUrl.trim();
  if (!trimmed || trimmed.startsWith("#") || CONTROL_CHAR_REGEX.test(trimmed)) {
    return null;
  }

  if (trimmed === "/" || /^\/[^/\\]/.test(trimmed)) {
    return getURL(trimmed);
  }

  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol === "http:" || parsed.protocol === "https:") {
      return trimmed;
    }
  } catch {
    return null;
  }

  return null;
}

/**
 * Validates and normalizes a 3- or 6-digit hex color into `#RRGGBB` / `#RGB`.
 *
 * @param {unknown} rawColor
 * @returns {string | null}
 */
export function sanitizeHexColor(rawColor) {
  if (typeof rawColor !== "string") {
    return null;
  }

  const match = rawColor.trim().match(HEX_COLOR_REGEX);
  return match ? `#${match[1]}` : null;
}

/**
 * Validates and normalizes an image URL, allowing safe command URLs and
 * protocol-relative (`//`) CDN paths.
 *
 * @param {unknown} rawUrl
 * @returns {string | null}
 */
export function sanitizeImageUrl(rawUrl) {
  const commandUrl = sanitizeCommandUrl(rawUrl);
  if (commandUrl) {
    return commandUrl;
  }

  if (typeof rawUrl !== "string") {
    return null;
  }

  const trimmed = rawUrl.trim();
  if (
    !trimmed.startsWith("//") ||
    trimmed.startsWith("///") ||
    CONTROL_CHAR_REGEX.test(trimmed)
  ) {
    return null;
  }

  try {
    const parsed = new URL(trimmed, "https://example.invalid");
    if (parsed.protocol === "http:" || parsed.protocol === "https:") {
      return trimmed;
    }
  } catch {
    return null;
  }

  return null;
}

/**
 * Normalizes a URL for deduplication by trimming whitespace and trailing slashes.
 *
 * @param {string | null | undefined} url
 * @returns {string | null}
 */
export function normalizeUrl(url) {
  if (!url) {
    return null;
  }

  const trimmed = url.trim();
  return trimmed === "/" ? "/" : trimmed.replace(/\/+$/, "");
}

/**
 * Builds a canonical tag route URL when an ID is available, falling back to the
 * legacy tag-by-name route when only a string/name is known.
 *
 * @param {{ id?: number | string | null, name?: string | null, slug?: string | null }} tag
 * @returns {string}
 */
export function buildTagUrl({ id, name, slug }) {
  if (id != null && slug) {
    return getURL(`/tag/${encodeURIComponent(slug)}/${id}`);
  }

  if (id != null && name) {
    return getURL(`/tag/${encodeURIComponent(name)}/${id}`);
  }

  return getURL(`/tag/${encodeURIComponent(name || slug || "")}`);
}
