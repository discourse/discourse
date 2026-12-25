import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { isDestroying } from "@ember/destroyable";
import { action } from "@ember/object";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { GROUP_VISIBILITY_LEVELS } from "discourse/lib/constants";
import discourseDebounce from "discourse/lib/debounce";
import { removeAccents, slugify } from "discourse/lib/utilities";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DInputTip from "discourse/ui-kit/d-input-tip";
import { i18n } from "discourse-i18n";

const SLUG_CHECK_DELAY = 500;

export default class GroupFormGeneral extends Component {
  @service siteSettings;

  @tracked slugTip;

  #slugEdited = false;

  @action
  async onJoinMethodSet(value, { set, name }) {
    await set(name, value);

    // Joining freely or by request needs a group that users can see.
    if (
      value !== "invite" &&
      this.args.transientData.visibility_level >
        GROUP_VISIBILITY_LEVELS.logged_on_users
    ) {
      await set("visibility_level", GROUP_VISIBILITY_LEVELS.public);
    }
  }

  @action
  async onNameSet(value, { set, name }) {
    await set(name, value);

    if (this.#slugEdited) {
      return;
    }

    const slug = slugify(removeAccents(value ?? ""))
      .slice(0, this.siteSettings.max_username_length)
      .replace(/-+$/, "");

    await set("name", slug);
    this.#scheduleSlugCheck();
  }

  @action
  async onSlugSet(value, { set, name }) {
    // Emptying the slug hands it back to the group name.
    this.#slugEdited = !!value;
    await set(name, value);
    this.#scheduleSlugCheck();
  }

  async #checkSlug() {
    const slug = this.args.transientData.name;

    if (!slug) {
      return;
    }

    const error = await this.args.slugError(slug);

    if (isDestroying(this) || slug !== this.args.transientData.name) {
      return;
    }

    this.slugTip = error
      ? { failed: true, reason: error }
      : { reason: i18n("groups.form.slug_available") };
  }

  #scheduleSlugCheck() {
    this.slugTip = null;
    discourseDebounce(this, this.#checkSlug, SLUG_CHECK_DELAY);
  }

  <template>
    <@form.Section ...attributes>
      <@form.Field
        @name="full_name"
        @onSet={{this.onNameSet}}
        @showOptional={{false}}
        @title={{i18n "groups.form.name"}}
        @type="input"
        as |field|
      >
        <field.Control maxlength="100" />
      </@form.Field>

      <@form.Field
        @name="name"
        @onSet={{this.onSlugSet}}
        @title={{i18n "groups.form.slug"}}
        @type="input"
        @validation="required"
        as |field|
      >
        <field.Control @before="/g/" />
        {{#unless field.error}}
          <DInputTip
            class="group-form__slug-tip"
            @validation={{this.slugTip}}
          />
        {{/unless}}
      </@form.Field>

      <@form.Field
        @format="full"
        @name="bio_raw"
        @showOptional={{false}}
        @title={{i18n "groups.form.description"}}
        @type="composer"
        as |field|
      >
        <field.Control />
      </@form.Field>

      <@form.Field
        @format="full"
        @name="owner_usernames"
        @showOptional={{false}}
        @title={{i18n "groups.form.owners"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <EmailGroupUserChooser
            class="group-form__owners"
            @id={{field.id}}
            @onChange={{field.set}}
            @options={{hash filterPlaceholder="groups.selector_placeholder"}}
            @value={{field.value}}
          />
        </field.Control>
      </@form.Field>

      <@form.Field
        @format="full"
        @name="usernames"
        @showOptional={{false}}
        @title={{i18n "groups.form.members"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <EmailGroupUserChooser
            class="group-form__members"
            @id={{field.id}}
            @onChange={{field.set}}
            @options={{hash filterPlaceholder="groups.selector_placeholder"}}
            @value={{field.value}}
          />
        </field.Control>
      </@form.Field>

      <PluginOutlet
        @name="group-edit"
        @outletArgs={{lazyHash
          form=@form
          group=@group
          transientData=@transientData
        }}
      />

      <@form.Field
        @format="full"
        @name="join_method"
        @onSet={{this.onJoinMethodSet}}
        @showOptional={{false}}
        @title={{i18n "groups.manage.membership.join_method_title"}}
        @type="radio-group"
        as |field|
      >
        <field.Control class="group-form__join-options" as |radioGroup|>
          <radioGroup.Radio @value="invite">
            {{i18n "groups.manage.membership.join_method.invite"}}
          </radioGroup.Radio>
          <radioGroup.Radio @value="request">
            {{i18n "groups.manage.membership.join_method.request"}}
          </radioGroup.Radio>
          <radioGroup.Radio @value="free">
            {{i18n "groups.manage.membership.join_method.free"}}
          </radioGroup.Radio>
        </field.Control>
      </@form.Field>

      {{#if (eq @transientData.join_method "request")}}
        <@form.Field
          @format="full"
          @name="membership_request_template"
          @showOptional={{false}}
          @title={{i18n "groups.membership_request_template"}}
          @type="textarea"
          as |field|
        >
          <field.Control maxlength="5000" @autoResize={{true}} />
        </@form.Field>
      {{/if}}

      <@form.Field
        @name="public_exit"
        @title={{i18n "groups.public_exit"}}
        @type="checkbox"
        as |field|
      >
        <field.Control />
      </@form.Field>
    </@form.Section>
  </template>
}
