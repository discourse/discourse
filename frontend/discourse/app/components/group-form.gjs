import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import GroupFormAccess from "discourse/components/group-form/access";
import GroupFormGeneral from "discourse/components/group-form/general";
import GroupFormMemberExperience from "discourse/components/group-form/member-experience";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { GROUP_VISIBILITY_LEVELS } from "discourse/lib/constants";
import { NotificationLevels } from "discourse/lib/notification-levels";
import Group from "discourse/models/group";
import DFloatingControlBar from "discourse/ui-kit/d-floating-control-bar";
import DPageHeader from "discourse/ui-kit/d-page-header";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

const SHOW_ADVANCED_KEY = "group_form_show_advanced";
const GENERAL_TAB = "general";
const ADVANCED_TABS = ["access", "member_experience"];

function privateNameNotice(data) {
  if (!data.name || data.visibility_level === GROUP_VISIBILITY_LEVELS.public) {
    return;
  }

  if (data.primary_group) {
    return i18n("admin.groups.manage.alert.primary_group", {
      group_name: data.name,
    });
  }

  const hasFlair =
    (data.flair_type === "icon" && data.flair_icon) ||
    (data.flair_type === "image" && data.flair_url);

  if (hasFlair) {
    return i18n("admin.groups.manage.alert.flair_group", {
      group_name: data.name,
    });
  }
}

const NavItem = <template>
  <li
    class={{dConcatClass "group-form__nav-item" (if @active "active")}}
    data-tab={{@tab}}
  >
    <a class={{if @active "active"}} href {{on "click" @onSelect}}>
      {{@label}}
    </a>
  </li>
</template>;

export default class GroupForm extends Component {
  @service groupAutomaticMembersDialog;
  @service keyValueStore;
  @service router;
  @service site;
  @service siteSettings;

  @tracked formApi;
  @tracked selectedTab = GENERAL_TAB;
  @tracked
  showAdvanced = this.keyValueStore.getItem(SHOW_ADVANCED_KEY) === "true";

  formData = {
    full_name: "",
    name: "",
    bio_raw: "",
    owner_usernames: [],
    usernames: [],
    join_method: "invite",
    membership_request_template: "",
    public_exit: false,
    visibility_level: 0,
    members_visibility_level: 0,
    mentionable_level: 0,
    messageable_level: 0,
    automatic_membership_email_domains: [],
    associated_group_ids: [],
    incoming_email: "",
    primary_group: false,
    publish_read_state: false,
    grant_trust_level: 0,
    title: "",
    default_notification_level: NotificationLevels.WATCHING,
    flair_type: "none",
    flair_icon: null,
    flair_upload_id: null,
    flair_url: null,
    flair_bg_color: "",
    flair_color: "",
  };

  #pendingSlugChecks = new Map();

  get tabs() {
    return [GENERAL_TAB, ...ADVANCED_TABS].map((tab) => ({
      name: tab,
      label: i18n(`groups.form.tabs.${tab}`),
    }));
  }

  get unsavedChangesLabel() {
    return this.formApi?.isDirty ? i18n("groups.form.unsaved_changes") : "";
  }

  @action
  cancel() {
    this.router.transitionTo("groups");
  }

  @action
  registerFormApi(api) {
    this.formApi = api;
  }

  @action
  async save(data) {
    const group = this.args.group;
    group.setProperties(this.#groupProperties(data));

    const accepted = await this.groupAutomaticMembersDialog.showConfirm(
      group.id,
      group.automatic_membership_email_domains
    );

    if (!accepted) {
      return;
    }

    try {
      const created = await group.create();
      this.#addToSiteGroups(created);
      this.formApi.commit();
      this.router.transitionTo("group.index", group.name);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  selectTab(tab, event) {
    event?.preventDefault();
    this.selectedTab = tab;
  }

  /**
   * @param {string} slug
   * @returns {Promise<string | undefined>} why the slug cannot be used, if it cannot
   */
  @action
  async slugError(slug) {
    const { min_username_length: min, max_username_length: max } =
      this.siteSettings;

    if (slug.length < min) {
      return i18n("form_kit.errors.too_short", { count: min });
    }

    if (slug.length > max) {
      return i18n("form_kit.errors.too_long", { count: max });
    }

    let result;
    try {
      result = await this.#checkSlug(slug);
    } catch {
      // The server validates the slug again when the group is saved.
      return;
    }

    if (!result.available) {
      return result.errors?.join(" ") || i18n("groups.form.slug_not_available");
    }
  }

  @action
  submit() {
    return this.formApi.submit();
  }

  @action
  toggleAdvanced() {
    this.showAdvanced = !this.showAdvanced;
    this.keyValueStore.setItem(SHOW_ADVANCED_KEY, this.showAdvanced.toString());

    if (!this.showAdvanced) {
      this.selectedTab = GENERAL_TAB;
    }
  }

  @action
  async validate(data, { addError }) {
    let generalTabInvalid = !data.name;

    if (data.name) {
      const message = await this.slugError(data.name);

      if (message) {
        addError("name", { title: i18n("groups.form.slug"), message });
        generalTabInvalid = true;
      }
    }

    if (generalTabInvalid) {
      this.selectedTab = GENERAL_TAB;
    }
  }

  #addToSiteGroups(created) {
    const fullName = created.full_name || created.name;

    // Matches the shape `SiteSerializer#groups` sends.
    this.site.groups.push({
      id: created.id,
      name: created.name,
      full_name: fullName,
      display_name: fullName,
      flair_url: created.flair_url,
      flair_bg_color: created.flair_bg_color,
      flair_color: created.flair_color,
      automatic: created.automatic,
    });
  }

  // A check is shared only while it runs, so that a slug can be tried again.
  #checkSlug(slug) {
    if (!this.#pendingSlugChecks.has(slug)) {
      const check = Group.checkName(slug);
      const forget = () => this.#pendingSlugChecks.delete(slug);
      check.then(forget, forget);
      this.#pendingSlugChecks.set(slug, check);
    }

    return this.#pendingSlugChecks.get(slug);
  }

  #flairProperties(data) {
    const hasIcon = data.flair_type === "icon";
    const hasImage = data.flair_type === "image";
    const hasFlair = hasIcon || hasImage;

    return {
      flair_type: hasFlair ? data.flair_type : null,
      flair_icon: hasIcon ? data.flair_icon : null,
      flair_upload_id: hasImage ? data.flair_upload_id : null,
      flair_url: hasImage ? data.flair_url : null,
      flair_bg_color: hasFlair ? data.flair_bg_color : null,
      flair_color: hasIcon ? data.flair_color : null,
    };
  }

  #groupProperties(data) {
    return {
      full_name: (data.full_name ?? "").trim(),
      name: data.name,
      bio_raw: data.bio_raw,
      ownerUsernames: data.owner_usernames.join(","),
      usernames: data.usernames.join(","),
      public_admission: data.join_method === "free",
      allow_membership_requests: data.join_method === "request",
      membership_request_template: data.membership_request_template,
      public_exit: data.public_exit,
      visibility_level: data.visibility_level,
      members_visibility_level: data.members_visibility_level,
      mentionable_level: data.mentionable_level,
      messageable_level: data.messageable_level,
      automatic_membership_email_domains:
        data.automatic_membership_email_domains.join("|"),
      // Left unset when empty, because an empty list is saved as a change.
      associated_group_ids: data.associated_group_ids.length
        ? data.associated_group_ids
        : undefined,
      incoming_email: data.incoming_email,
      primary_group: data.primary_group,
      publish_read_state: data.publish_read_state,
      grant_trust_level: data.grant_trust_level,
      title: data.title,
      default_notification_level: data.default_notification_level,
      ...this.#flairProperties(data),
    };
  }

  <template>
    <div class="group-form" ...attributes>
      <DPageHeader
        class="group-form__header"
        @collapseActionsOnMobile={{false}}
        @hideTabs={{not this.showAdvanced}}
        @titleLabel={{i18n "groups.form.title"}}
      >
        <:actions>
          <DToggleSwitch
            class="group-form__advanced-toggle"
            @label="groups.form.advanced_settings"
            @state={{this.showAdvanced}}
            {{on "click" this.toggleAdvanced}}
          />
        </:actions>
        <:tabs>
          {{#each this.tabs as |tab|}}
            <NavItem
              @active={{eq tab.name this.selectedTab}}
              @label={{tab.label}}
              @onSelect={{fn this.selectTab tab.name}}
              @tab={{tab.name}}
            />
          {{/each}}
        </:tabs>
      </DPageHeader>

      <Form
        @commitOnSubmit={{false}}
        @data={{this.formData}}
        @onRegisterApi={{this.registerFormApi}}
        @onSubmit={{this.save}}
        @validate={{this.validate}}
        as |form transientData|
      >
        {{! Inactive panels stay rendered so their fields keep validating. }}
        <div
          class="group-form__panel"
          data-tab="general"
          hidden={{not (eq this.selectedTab "general")}}
        >
          <GroupFormGeneral
            @form={{form}}
            @group={{@group}}
            @slugError={{this.slugError}}
            @transientData={{transientData}}
          />
        </div>

        {{#if this.showAdvanced}}
          <div
            class="group-form__panel"
            data-tab="access"
            hidden={{not (eq this.selectedTab "access")}}
          >
            <GroupFormAccess
              @form={{form}}
              @group={{@group}}
              @transientData={{transientData}}
            />
          </div>

          <div
            class="group-form__panel"
            data-tab="member_experience"
            hidden={{not (eq this.selectedTab "member_experience")}}
          >
            <GroupFormMemberExperience
              @form={{form}}
              @transientData={{transientData}}
            />
          </div>
        {{/if}}

        {{#let (privateNameNotice transientData) as |notice|}}
          {{#if notice}}
            <form.Alert @icon="triangle-exclamation" @type="warning">
              {{notice}}
            </form.Alert>
          {{/if}}
        {{/let}}

        {{! The visible button is outside the form, so this one lets Enter submit. }}
        <button hidden type="submit"></button>
      </Form>

      <DFloatingControlBar
        class="group-form__control-bar"
        @discardLabel={{i18n "cancel"}}
        @label={{this.unsavedChangesLabel}}
        @onDiscard={{this.cancel}}
        @onSave={{this.submit}}
        @saveButtonId="save-group"
        @saveLabel={{i18n "groups.form.create"}}
      />
    </div>
  </template>
}
