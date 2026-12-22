import EmberObject from "@ember/object";
import { ajax } from "discourse/lib/ajax";

/** `/admin/email/preview` response. */
export interface EmailPreviewFields {
  subject: string | null;
  html_content: string;
  text_content: string;
  missing_translations?: string[];
}

/** Parameters identifying an email preview or preview test send. */
export interface EmailPreviewParams {
  username: string | null | undefined;
  lastSeen?: string | null;
  emailType?: string | null;
  locale?: string | null;
  themeId?: number | string | null;
}

/** Message types, editable templates, and custom themes available to administrators. */
export interface EmailPreviewCatalog {
  message_types: { id: string; title: string }[];
  email_templates: { id: string; title: string }[];
  branding_themes: { id: number; title: string }[];
}

function serializeParams({
  username,
  lastSeen,
  emailType,
  locale,
  themeId,
}: EmailPreviewParams) {
  return {
    last_seen_at: lastSeen || oneWeekAgo(),
    username,
    email_type: emailType,
    locale,
    theme_id: themeId,
  };
}

// eslint-disable-next-line @typescript-eslint/no-empty-object-type, @typescript-eslint/no-unsafe-declaration-merging
export default interface EmailPreview extends EmailPreviewFields {}

// eslint-disable-next-line @typescript-eslint/no-unsafe-declaration-merging
export default class EmailPreview extends EmberObject {
  static findTypes(): Promise<EmailPreviewCatalog> {
    return ajax("/admin/email/preview-types.json");
  }

  static findPreview(params: EmailPreviewParams): Promise<EmailPreview> {
    return ajax("/admin/email/preview.json", {
      data: serializeParams(params),
    }).then((result: EmailPreviewFields) => EmailPreview.create(result));
  }

  static sendPreview(
    params: EmailPreviewParams & { email: string | null }
  ): Promise<{ success?: string; errors?: string | string[] | null }> {
    return ajax("/admin/email/send-preview.json", {
      type: "POST",
      data: {
        ...serializeParams(params),
        email: params.email,
      },
    });
  }
}

export function oneWeekAgo(): string {
  return moment().locale("en").subtract(7, "days").format("YYYY-MM-DD");
}

/** The application provides moment globally. */
declare const moment: typeof import("moment");
