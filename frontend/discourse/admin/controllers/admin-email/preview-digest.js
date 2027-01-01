import Controller from "@ember/controller";
import { withEmailPreview } from "discourse/admin/lib/email-preview-state";

export default class AdminEmailPreviewDigestController extends withEmailPreview(
  Controller
) {
  queryParams = [
    "username",
    { lastSeen: "last_seen_at" },
    { emailType: "email_type" },
    "locale",
    { themeId: "theme_id" },
  ];
}
