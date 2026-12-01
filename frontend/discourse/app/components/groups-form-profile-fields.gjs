import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import EmberObject, { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import GroupFlairInputs from "discourse/components/group-flair-inputs";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import Group from "discourse/models/group";
import DEditor from "discourse/ui-kit/d-editor";
import DInputTip from "discourse/ui-kit/d-input-tip";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

export default class GroupsFormProfileFields extends Component {
  @service currentUser;
  @service siteSettings;

  @tracked basicNameValidation;

  /** @type {string | null | undefined} */
  @tracked nameInput = this.args.model?.name || null;
  @tracked uniqueNameValidation;

  constructor() {
    super(...arguments);

    if (!this.nameInput) {
      schedule("afterRender", () => this.args.setDisableSave?.(true));
    }
  }

  get canEdit() {
    return !this.args.model?.automatic;
  }

  get nameValidation() {
    return this.uniqueNameValidation
      ? this.uniqueNameValidation
      : this.basicNameValidation;
  }

  @action
  validateName() {
    if (this.nameInput === this.args.model?.name) {
      return;
    }

    if (this.nameInput === undefined) {
      return this.#failedInputValidation();
    }

    if (this.nameInput === "") {
      this.uniqueNameValidation = null;
      return this.#failedInputValidation(i18n("admin.groups.new.name.blank"));
    }

    if (this.nameInput.length < this.siteSettings.min_username_length) {
      return this.#failedInputValidation(
        i18n("admin.groups.new.name.too_short")
      );
    }

    if (this.nameInput.length > this.siteSettings.max_username_length) {
      return this.#failedInputValidation(
        i18n("admin.groups.new.name.too_long")
      );
    }

    discourseDebounce(this, this.#checkGroupName, 500);

    return this.#failedInputValidation(i18n("admin.groups.new.name.checking"));
  }

  #checkGroupName() {
    if (isEmpty(this.nameInput)) {
      return;
    }

    Group.checkName(this.nameInput)
      .then((response) => {
        if (response.available) {
          this.uniqueNameValidation = EmberObject.create({
            ok: true,
            reason: i18n("admin.groups.new.name.available"),
          });

          this.args.setDisableSave?.(false);
          this.args.model.set("name", this.nameInput);
        } else {
          let reason;

          if (response.errors) {
            reason = response.errors.join(" ");
          } else {
            reason = i18n("admin.groups.new.name.not_available");
          }

          this.uniqueNameValidation = null;
          this.#failedInputValidation(reason);
        }
      })
      .catch(popupAjaxError);
  }

  #failedInputValidation(reason) {
    this.args.setDisableSave?.(true);

    const options = { failed: true };
    if (reason) {
      options.reason = reason;
    }
    this.basicNameValidation = EmberObject.create(options);
  }

  <template>
    <div ...attributes>
      {{#if this.canEdit}}
        {{#if this.currentUser.can_create_group}}
          <div class="control-group">
            <label class="control-label" for="name">{{i18n
                "groups.name"
              }}</label>

            <DTextField
              class="input-xxlarge group-form-name"
              @name="name"
              @onChangeImmediate={{this.validateName}}
              @placeholderKey="admin.groups.name_placeholder"
              @value={{this.nameInput}}
            />

            <DInputTip @validation={{this.nameValidation}} />
          </div>
        {{/if}}

        <div class="control-group">
          <label class="control-label" for="full_name">{{i18n
              "groups.manage.full_name"
            }}</label>

          <DTextField
            class="input-xxlarge group-form-full-name"
            @name="full_name"
            @value={{@model.full_name}}
          />
        </div>
      {{/if}}

      <div class="control-group">
        <label class="control-label" for="bio">{{i18n "groups.bio"}}</label>
        <DEditor
          class="group-form-bio input-xxlarge"
          @value={{@model.bio_raw}}
        />
      </div>

      {{#if @model.automatic}}
        <div class="control-group">
          <GroupFlairInputs @model={{@model}} />
        </div>
      {{/if}}

      {{#if this.canEdit}}
        {{yield}}

        <span>
          <PluginOutlet
            @connectorTagName="div"
            @name="group-edit"
            @outletArgs={{lazyHash group=@model}}
          />
        </span>
      {{/if}}
    </div>
  </template>
}
