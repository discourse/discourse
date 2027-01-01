import { i18n } from "discourse-i18n";

/**
 * Stops leaving the email style editor with unsaved changes and asks first;
 * discarding calls `onDiscard` and retries the transition. Shared by today's
 * editor route and the Email › Appearance feature tab.
 *
 * @param {any} dialog the dialog service
 * @param {any} transition the transition leaving the editor
 * @param {() => void} onDiscard called before the transition is retried
 */
export function confirmLeavingUnsavedEmailStyle(dialog, transition, onDiscard) {
  transition.abort();
  dialog.confirm({
    message: i18n("admin.customize.theme.unsaved_changes_alert"),
    confirmButtonLabel: "admin.customize.theme.discard",
    cancelButtonLabel: "admin.customize.theme.stay",
    didConfirm: () => {
      onDiscard();
      transition.retry();
    },
  });
}
