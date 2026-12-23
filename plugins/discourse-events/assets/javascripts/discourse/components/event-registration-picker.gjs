import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { uniqueId } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DNativeSelect, {
  DNativeSelectOption,
  NO_VALUE_OPTION,
} from "discourse/ui-kit/d-native-select";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";
import {
  ACCOUNT_ONLY,
  canCreateRegistrationForm,
  fetchRegistrationForm,
  listRegistrationForms,
  openRegistrationFormEditor,
  registrationFormManagementUrl,
  registrationFormsPath,
} from "../lib/registration-forms.js";
import EventRegistration from "./modal/event-registration.gjs";

const AdvancedRegistrationField = <template>
  <@form.Field
    @format="full"
    @helpText={{@notice}}
    @name="registrationForm"
    @onSet={{@onSelect}}
    @title={{i18n "event_registration.select"}}
    @type="select"
    as |field|
  >
    <field.Control
      class="event-registration-picker__select"
      @includeNone={{true}}
      @nonePlaceholder={{i18n "event_registration.none"}}
      @options={{@options}}
      {{didInsert @onStart}}
    />
    {{yield to="preview"}}
    {{yield to="error"}}
  </@form.Field>
</template>;

const CompactRegistrationField = <template>
  <div class="event-registration-picker">
    {{dIcon "clipboard-list"}}
    <div class="event-registration-picker__controls">
      {{#let (uniqueId) as |id|}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @useNewSelectControls}}
          <span class="sr-only" id={{id}}>{{i18n
              "event_registration.select"
            }}</span>
          <DSelect
            class="event-registration-picker__select"
            @ariaLabelledBy={{id}}
            @clearMode="keyboard"
            @noneOption={{true}}
            @onChange={{@onSelect}}
            @options={{@options}}
            @texts={{hash
              noneLabel=(i18n "event_registration.none")
              placeholder=(i18n "event_registration.none")
            }}
            @value={{@value}}
            {{didInsert @onStart}}
          />
        {{else}}
          <label class="sr-only" for={{id}}>{{i18n
              "event_registration.select"
            }}</label>
          <div
            class="event-registration-picker__selection
              {{unless @selectedTitle '--empty'}}"
          >
            <span
              aria-hidden="true"
              class="d-native-select event-registration-picker__sizer"
            >
              {{or @selectedTitle (i18n "event_registration.none")}}
            </span>
            {{yield
              (component DNativeSelect onChange=@onSelect value=@value)
              id
              to="select"
            }}
          </div>
        {{/if}}
      {{/let}}
      {{yield to="preview"}}
    </div>
    {{yield to="error"}}
    {{#if @notice}}
      <p class="event-registration-picker__notice"><small
        >{{@notice}}</small></p>
    {{/if}}
  </div>
</template>;

export default class EventRegistrationPicker extends Component {
  @service currentUser;
  @service dialog;
  @service modal;
  @service siteSettings;

  @tracked forms;
  @tracked error;

  #disconnectEditor;
  #listVersion = 0;
  #selectElement;

  willDestroy() {
    super.willDestroy(...arguments);
    this.#listVersion++;
    this.#disconnectEditor?.();
    window.removeEventListener("focus", this.refresh);
  }

  get canCreateForm() {
    return canCreateRegistrationForm(this.currentUser, this.siteSettings);
  }

  get #newFormUrl() {
    return getURL(
      this.currentUser.admin
        ? registrationFormsPath + "/new"
        : "/discourse-post-event/registration-forms/new"
    );
  }

  get notice() {
    if (this.args.selectedId) {
      return i18n("event_registration.host_notice");
    }
    if (!this.args.form && this.args.definition?.builtin === ACCOUNT_ONLY) {
      return i18n("event_registration.account_only_notice");
    }
  }

  get selectedTitle() {
    if (this.unavailableSelection) {
      return (
        this.args.definition?.title ||
        i18n("event_registration.library.removed_form")
      );
    }
    return this.forms?.find((form) => form.id === Number(this.args.selectedId))
      ?.title;
  }

  get selectOptions() {
    const options = (this.forms ?? []).map((item) => ({
      id: item.id,
      name: item.title,
    }));

    if (this.unavailableSelection) {
      options.push(
        selectOption(
          { id: this.args.selectedId, name: this.selectedTitle },
          { disabled: true }
        )
      );
    }

    if (this.canCreateForm) {
      options.push(
        selectOption(
          { id: "create", name: i18n("event_registration.create") },
          { divider: "before" }
        ),
        {
          id: "manage",
          name: i18n(
            this.currentUser.staff
              ? "event_registration.library.manage"
              : "event_registration.library.manage_mine"
          ),
        }
      );
    }

    return options;
  }

  get unavailableSelection() {
    return (
      this.forms &&
      this.args.selectedId &&
      !this.forms.some((form) => form.id === Number(this.args.selectedId))
    );
  }

  @action
  start(element) {
    this.#selectElement = element;
    this.refresh();
    window.addEventListener("focus", this.refresh);
  }

  @action
  async refresh() {
    const version = ++this.#listVersion;
    let forms, error;
    try {
      forms = await listRegistrationForms();
    } catch (e) {
      error = extractError(e);
    }
    if (version === this.#listVersion) {
      this.error = error;
      if (forms) {
        this.forms = forms;
      }
    }
  }

  @action
  select(value) {
    this.#disconnectEditor?.();
    this.#disconnectEditor = null;
    if (value === "create" || value === "manage") {
      if (this.#selectElement instanceof HTMLSelectElement) {
        this.#selectElement.value = this.args.selectedId ?? NO_VALUE_OPTION;
      }
      if (!this.canCreateForm) {
        return;
      }
      if (value === "create") {
        this.#openEditor();
      } else {
        this.#openManagement();
      }
      return;
    }
    const id = value ? Number(value) : null;
    const definition =
      id && id === this.args.originalId ? this.args.originalDefinition : null;
    this.args.onSelect(id, definition);
  }

  @action
  async preview() {
    try {
      const definition =
        this.args.definition ??
        (await fetchRegistrationForm(this.args.selectedId)).definition;
      if (this.args.onPreview) {
        this.args.onPreview(definition);
      } else {
        this.modal.show(EventRegistration, { model: { definition } });
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #openManagement() {
    const tab = window.open(
      registrationFormManagementUrl(this.currentUser),
      "_blank"
    );
    if (tab) {
      tab.opener = null;
    } else {
      this.dialog.alert(i18n("event_registration.library.management_blocked"));
    }
  }

  #openEditor() {
    this.#disconnectEditor = openRegistrationFormEditor(
      this.#newFormUrl,
      (form) => {
        this.#disconnectEditor = null;
        // An older list response can arrive after the editor saves.
        this.#listVersion++;
        this.forms = [
          ...(this.forms || []).filter(({ id }) => id !== form.id),
          form,
        ];
        this.error = null;
        this.args.onSelect(form.id, null);
      }
    );
    if (!this.#disconnectEditor) {
      this.dialog.alert(i18n("event_registration.editor_blocked"));
    }
  }

  <template>
    {{#let
      (if @form AdvancedRegistrationField CompactRegistrationField)
      as |Layout|
    }}
      <Layout
        @form={{@form}}
        @notice={{this.notice}}
        @onSelect={{this.select}}
        @onStart={{this.start}}
        @options={{this.selectOptions}}
        @selectedTitle={{this.selectedTitle}}
        @useNewSelectControls={{this.siteSettings.enable_new_select_controls}}
        @value={{@selectedId}}
      >
        <:select as |Control id|>
          <Control
            class="event-registration-picker__select"
            id={{id}}
            @includeNone={{true}}
            @nonePlaceholder={{i18n "event_registration.none"}}
            {{didInsert this.start}}
            as |select|
          >
            {{#each this.forms as |item|}}
              <select.Option @value={{item.id}}>{{item.title}}</select.Option>
            {{/each}}
            {{#if this.unavailableSelection}}
              <DNativeSelectOption
                disabled
                @selected={{@selectedId}}
                @value={{@selectedId}}
              >{{this.selectedTitle}}</DNativeSelectOption>
            {{/if}}
            {{#if this.canCreateForm}}
              <hr />
              <select.Option @value="create">{{i18n
                  "event_registration.create"
                }}</select.Option>
              <select.Option @value="manage">{{i18n
                  (if
                    this.currentUser.staff
                    "event_registration.library.manage"
                    "event_registration.library.manage_mine"
                  )
                }}</select.Option>
            {{/if}}
          </Control>
        </:select>
        <:preview>
          {{#if @selectedId}}
            <DButton
              class="btn-link"
              @action={{this.preview}}
              @label="event_registration.preview"
            />
          {{/if}}
        </:preview>
        <:error>
          {{#if this.error}}
            <div role="alert">{{this.error}}
              <DButton
                class="btn-default"
                @action={{this.refresh}}
                @label="event_registration.retry"
              /></div>
          {{/if}}
        </:error>
      </Layout>
    {{/let}}
  </template>
}
