import { next } from "@ember/runloop";

/**
 * Asks to confirm something that can't be undone, with the button that keeps
 * everything as it is first and focused.
 *
 * @param {import("discourse/dialog-holder/services/dialog").default} dialog
 * @param {object} options
 * @param {string} options.message
 * @param {string} options.cancelLabel
 * @param {string} options.confirmLabel
 * @param {string} [options.confirmClass]
 * @returns {Promise<boolean>}
 */
export default function confirmSafely(
  dialog,
  { message, cancelLabel, confirmLabel, confirmClass = "btn-default" }
) {
  return new Promise((resolve) => {
    dialog.dialog({
      message,
      type: "confirm",
      buttons: [
        { label: cancelLabel, class: "btn-primary" },
        {
          label: confirmLabel,
          class: confirmClass,
          action: () => resolve(true),
        },
      ],
      // Also runs once a button's own action is done, which is then too late.
      didCancel: () => resolve(false),
    });

    next(() => document.querySelector(".dialog-footer .btn")?.focus());
  });
}
