import Controller from "@ember/controller";
import EmberObject, { action, computed } from "@ember/object";
import { service } from "@ember/service";
import { compare, isEmpty } from "@ember/utils";
import FeatureTopicOnProfileModal from "discourse/components/modal/feature-topic-on-profile";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import cookie, { removeCookie } from "discourse/lib/cookie";
import { applyValueTransformer } from "discourse/lib/transformer";
import { i18n } from "discourse-i18n";

export default class ProfileController extends Controller {
  @service dialog;
  @service modal;

  subpageTitle = i18n("user.preferences_nav.profile");

  calendarOptions = [
    { name: i18n("download_calendar.google"), value: "google" },
    { name: i18n("download_calendar.outlook"), value: "outlook" },
    { name: i18n("download_calendar.office365"), value: "office365" },
    { name: i18n("download_calendar.apple"), value: "apple" },
    { name: i18n("download_calendar.ics"), value: "ics" },
  ];

  /** The topic picked in the featured topic field, kept until Save changes stores it. */
  #pickedFeaturedTopic = null;

  @computed("model.can_change_bio")
  get canChangeBio() {
    return this.model?.can_change_bio;
  }

  @computed("model.can_change_location")
  get canChangeLocation() {
    return this.model?.can_change_location;
  }

  @computed("model.can_change_website")
  get canChangeWebsite() {
    return this.model?.can_change_website;
  }

  @computed("model.can_upload_profile_header")
  get canUploadProfileHeader() {
    return this.model?.can_upload_profile_header;
  }

  @computed("model.can_upload_user_card_background")
  get canUploadUserCardBackground() {
    return this.model?.can_upload_user_card_background;
  }

  get saveAttrNames() {
    return applyValueTransformer(
      "preferences-save-attributes",
      [
        // An untouched featured topic field leaves the featured topic alone.
        ...(this.model?.featured_topic_id === undefined
          ? []
          : ["featured_topic_id"]),
        "bio_raw",
        "website",
        "location",
        "custom_fields",
        "user_fields",
        "profile_background_upload_url",
        "card_background_upload_url",
        "date_of_birth",
        "timezone",
        "default_calendar",
        "hide_profile",
      ],
      { page: "profile" }
    );
  }

  /** The featured topic field's value: a pick waiting for Save changes, otherwise the saved topic. */
  @computed("model.featured_topic_id", "model.featured_topic.id")
  get featuredTopicId() {
    const picked = this.model?.featured_topic_id;
    return picked === undefined
      ? (this.model?.featured_topic?.id ?? null)
      : picked;
  }

  @computed("model.user_fields.@each.value")
  get userFields() {
    let siteUserFields = this.site.user_fields;
    if (isEmpty(siteUserFields)) {
      return;
    }

    if (this.showEnforcedRequiredFieldsNotice) {
      return this._missingRequiredFields(
        this.site.user_fields,
        this.model.user_fields
      );
    }

    // Staff can edit fields that are not `editable`
    if (!this.currentUser.staff) {
      siteUserFields = siteUserFields.filter((field) => field.editable);
    }

    return siteUserFields
      .sort((a, b) => compare(a?.position, b?.position))
      .map((field) => {
        const value = this.model.user_fields?.[field.id.toString()];
        return EmberObject.create({ field, value });
      });
  }

  @computed("model.isCurrent", "currentUser.needs_required_fields_check")
  get showEnforcedRequiredFieldsNotice() {
    return this.model.isCurrent && this.currentUser.needs_required_fields_check;
  }

  @computed("model.user_option.default_calendar")
  get canChangeDefaultCalendar() {
    return this.model?.user_option?.default_calendar !== "none_selected";
  }

  @action
  async showFeaturedTopicModal() {
    await this.modal.show(FeatureTopicOnProfileModal, {
      model: {
        user: this.model,
        setFeaturedTopic: (v) => this.set("model.featured_topic", v),
      },
    });
    document.querySelector(".feature-topic-on-profile-btn")?.focus();
  }

  @action
  changeFeaturedTopic(topicId, topic) {
    this.#pickedFeaturedTopic = topic;
    this.model.set("featured_topic_id", topicId);
  }

  @action
  clearFeaturedTopicFromProfile() {
    this.dialog.yesNoConfirm({
      message: i18n("user.feature_topic_on_profile.clear.warning"),
      didConfirm: () => {
        return ajax(`/u/${this.model.username}/clear-featured-topic`, {
          type: "PUT",
        })
          .then(() => {
            this.model.set("featured_topic", null);
          })
          .catch(popupAjaxError);
      },
    });
  }

  @action
  useCurrentTimezone() {
    this.model.set("user_option.timezone", moment.tz.guess(true));
  }

  @action
  profileBackgroundUploadDone(upload) {
    this.model.set("profile_background_upload_url", upload.url);
  }

  @action
  cardBackgroundUploadDone(upload) {
    this.model.set("card_background_upload_url", upload.url);
  }

  @action
  save() {
    this.set("saved", false);

    // Update the user fields
    this.send("_updateUserFields");

    return this.model
      .save(this.saveAttrNames)
      .then(({ user }) => {
        this.model.set("bio_cooked", user.bio_cooked);
        if (this.model.featured_topic_id !== undefined) {
          this.model.setProperties({
            featured_topic: this.#pickedFeaturedTopic,
            featured_topic_id: undefined,
          });
        }

        if (this.model.isCurrent) {
          this.currentUser.set("needs_required_fields_check", false);
        }

        this.set("saved", true);

        const destinationUrl = cookie("destination_url");
        if (destinationUrl) {
          removeCookie("destination_url", { path: "/" });
          window.location.href = destinationUrl;
        }
      })
      .catch(popupAjaxError);
  }

  _missingRequiredFields(siteFields, userFields) {
    return siteFields
      .filter((siteField) => {
        const value = userFields[siteField.id];
        // Number fields can legitimately hold 0.
        return (
          siteField.requirement === "for_all_users" && value !== 0 && !value
        );
      })
      .map((field) => EmberObject.create({ field, value: "" }));
  }

  @action
  _updateUserFields() {
    const model = this.model,
      userFields = this.userFields;

    if (!isEmpty(userFields)) {
      const modelFields = model.get("user_fields");
      if (!isEmpty(modelFields)) {
        userFields.forEach(function (uf) {
          const value = uf.get("value");
          modelFields[uf.get("field.id").toString()] = isEmpty(value)
            ? null
            : value;
        });
      }
    }
  }
}
