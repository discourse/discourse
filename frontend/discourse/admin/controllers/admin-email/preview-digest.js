import Controller from "@ember/controller";
import { dependentKeyCompat } from "@ember/object/compat";
import { getOwner } from "@ember/owner";
import EmailPreviewState from "discourse/admin/lib/email-preview-state";

export default class AdminEmailPreviewDigestController extends Controller {
  queryParams = [
    "username",
    { lastSeen: "last_seen_at" },
    { emailType: "email_type" },
    "locale",
    { themeId: "theme_id" },
  ];

  state = new EmailPreviewState(getOwner(this));

  /** @type {string | null | undefined} */
  @dependentKeyCompat
  get username() {
    return this.state.username;
  }

  set username(value) {
    this.state.username = value;
  }

  /** @type {string | null} */
  @dependentKeyCompat
  get lastSeen() {
    return this.state.lastSeen;
  }

  set lastSeen(value) {
    this.state.lastSeen = value;
  }

  @dependentKeyCompat
  get emailType() {
    return this.state.emailType;
  }

  set emailType(value) {
    this.state.emailType = value;
  }

  /** @type {string | null} */
  @dependentKeyCompat
  get locale() {
    return this.state.locale;
  }

  set locale(value) {
    this.state.locale = value;
  }

  @dependentKeyCompat
  get themeId() {
    return this.state.themeId;
  }

  set themeId(value) {
    this.state.themeId = value;
  }
}
