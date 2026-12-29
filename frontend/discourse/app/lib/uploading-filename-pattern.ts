import escapeRegExp from "discourse/lib/escape-regexp";
import { i18n } from "discourse-i18n";

/**
 * Builds the regular expression source that matches the placeholder text an
 * upload has while it's uploading ("Uploading: image.png…"), in the current
 * language. The texts around the file name come from the translation, as
 * languages differ in punctuation and spacing.
 *
 * @param filenamePattern - Regular expression source for the file name, usually a capture group.
 * @returns Regular expression source, without anchors.
 */
export default function uploadingFilenamePattern(
  filenamePattern: string
): string {
  const [before, after = ""] = i18n("uploading_filename", {
    filename: "%placeholder%",
  }).split("%placeholder%");

  return (
    escapeRegExp(before.trim()) +
    "\\s?" +
    filenamePattern +
    "\\s?" +
    escapeRegExp(after.trim())
  );
}
