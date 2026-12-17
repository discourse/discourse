import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action, getProperties, setProperties } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { applyValueTransformer } from "discourse/lib/transformer";
import { i18n } from "discourse-i18n";

const EMAIL_LEVELS = {
  ALWAYS: 0,
  ONLY_WHEN_AWAY: 1,
  NEVER: 2,
};

export default class EmailsController extends Controller {
  @tracked formData;
  @tracked saved = false;

  subpageTitle = i18n("user.preferences_nav.emails");

  previousRepliesOptions = [
    { name: i18n("user.email_previous_replies.always"), value: 0 },
    { name: i18n("user.email_previous_replies.unless_emailed"), value: 1 },
    { name: i18n("user.email_previous_replies.never"), value: 2 },
  ];

  emailLevelOptions = [
    { name: i18n("user.email_level.always"), value: EMAIL_LEVELS.ALWAYS },
    {
      name: i18n("user.email_level.only_when_away"),
      value: EMAIL_LEVELS.ONLY_WHEN_AWAY,
    },
    { name: i18n("user.email_level.never"), value: EMAIL_LEVELS.NEVER },
  ];

  alwaysOrNever = [
    { name: i18n("user.email_level.always"), value: true },
    { name: i18n("user.email_level.never"), value: false },
  ];

  mailingListOptions = [
    { name: i18n("user.email_preferences.including_mine"), value: 1 },
    { name: i18n("user.email_preferences.except_mine"), value: 2 },
    { name: i18n("user.email_level.never"), value: 0 },
  ];

  get saveAttrNames() {
    return applyValueTransformer(
      "preferences-save-attributes",
      [
        "email_level",
        "email_messages_level",
        "mailing_list_mode",
        "mailing_list_mode_frequency",
        "email_digests",
        "email_in_reply_to",
        "email_previous_replies",
        "digest_after_minutes",
        "include_tl0_in_digests",
      ],
      { page: "emails" }
    );
  }

  get unsubscribedValues() {
    return {
      email_level: EMAIL_LEVELS.NEVER,
      email_messages_level: EMAIL_LEVELS.NEVER,
      digest_frequency: 0,
      mailing_list_frequency: 0,
      ...Object.fromEntries(
        this.model.user_option.plugin_email_options.map((name) => [
          name,
          "never",
        ])
      ),
    };
  }

  get digestFrequencies() {
    const current = this.formData.digest_frequency;
    const frequencies = [
      { name: i18n("user.email_level.never"), value: 0 },
      { name: i18n("user.email_digests.every_30_minutes"), value: 30 },
      { name: i18n("user.email_digests.every_hour"), value: 60 },
      { name: i18n("user.email_digests.daily"), value: 1440 },
      { name: i18n("user.email_digests.weekly"), value: 10080 },
      { name: i18n("user.email_digests.every_month"), value: 43200 },
      { name: i18n("user.email_digests.every_six_months"), value: 259200 },
    ];

    if (!frequencies.some(({ value }) => value === current)) {
      frequencies.push({
        name: i18n("user.email_digests.every_x_days", {
          count: Math.round(current / 1440),
        }),
        value: current,
      });
    }

    return frequencies;
  }

  reset() {
    const options = this.model.user_option;

    this.saved = false;
    this.formData = {
      ...getProperties(options, Object.keys(this.unsubscribedValues)),
      digest_frequency: options.email_digests
        ? options.digest_after_minutes
        : 0,
      email_in_reply_to: Boolean(options.email_in_reply_to),
      email_previous_replies: options.email_previous_replies,
      include_tl0_in_digests: Boolean(options.include_tl0_in_digests),
      mailing_list_frequency: options.mailing_list_mode
        ? options.mailing_list_mode_frequency
        : 0,
    };
  }

  @action
  submit({ digest_frequency, mailing_list_frequency, ...options }) {
    options.email_digests = digest_frequency > 0;
    if (options.email_digests) {
      options.digest_after_minutes = digest_frequency;
    }

    options.mailing_list_mode = mailing_list_frequency > 0;
    if (options.mailing_list_mode) {
      options.mailing_list_mode_frequency = mailing_list_frequency;
    }

    setProperties(this.model.user_option, options);
    return this.save();
  }

  @action
  save() {
    this.saved = false;
    return this.model
      .save(this.saveAttrNames)
      .then(() => {
        this.saved = true;
      })
      .catch(popupAjaxError);
  }
}
