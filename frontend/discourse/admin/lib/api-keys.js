import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

export function formatApiKeyExpiry(expiresAt, format = "lll") {
  return expiresAt
    ? moment(expiresAt).format(format)
    : i18n("admin.api.never_expires");
}

export function handleApiKeyError(error, router) {
  const nonce = error.jqXHR?.responseJSON?.second_factor_challenge_nonce;
  if (nonce) {
    router.transitionTo("second-factor-auth", { queryParams: { nonce } });
  } else {
    popupAjaxError(error);
  }
}
