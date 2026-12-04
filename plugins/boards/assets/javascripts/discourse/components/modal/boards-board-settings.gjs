import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { fn, hash } from "@ember/helper";
import { action } from "@ember/object";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import AdvancedModeToggle from "discourse/components/advanced-mode-toggle";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import discourseDebounce from "discourse/lib/debounce";
import { slugify } from "discourse/lib/utilities";
import CategorySelector from "discourse/select-kit/components/category-selector";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DModal from "discourse/ui-kit/d-modal";
import dScrollIntoView from "discourse/ui-kit/modifiers/d-scroll-into-view";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import { i18n } from "discourse-i18n";
import { buildDefaultBoardAcl } from "../../lib/boards-access-control.js";
import { loadCategories } from "../../lib/boards-categories.js";
import BoardsAccessControlField from "../boards-access-control-field.gjs";
import BoardsEditableTitle from "../boards-editable-title.gjs";

const CONSTRAINT_TYPE_OPTIONS = [
  {
    id: "categories",
    name: i18n("boards.manage.constraint_categories"),
  },
  { id: "tags", name: i18n("boards.manage.constraint_tags") },
  {
    id: "categories_and_tags",
    name: i18n("boards.manage.constraint_categories_and_tags"),
  },
];

function inferConstraintType(categoryIds, tagNames) {
  const hasCats = categoryIds?.length > 0;
  const hasTags = tagNames?.length > 0;
  if (hasCats && hasTags) {
    return "categories_and_tags";
  } else if (hasCats) {
    return "categories";
  } else if (hasTags) {
    return "tags";
  }
  return null;
}

const CARD_STYLE_OPTIONS = [
  {
    id: "detailed",
    name: i18n("boards.manage.card_style_detailed"),
  },
  { id: "simple", name: i18n("boards.manage.card_style_simple") },
];

export default class BoardsBoardSettings extends Component {
  @service dialog;
  @service site;
  @service siteSettings;

  @tracked showAdvanced = false;

  constraintWarning = null;
  reloadAfterSave = false;

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this._constraintCheckTimer);
  }

  @cached
  get formData() {
    const board = this.args.model.board || {
      show_tags: true,
      acl: buildDefaultBoardAcl(this.site, this.siteSettings),
    };

    return {
      name: board.name || "",
      slug: board.slug || "",
      description_raw: board.description_raw || "",
      constraint_type: inferConstraintType(board.category_ids, board.tag_names),
      category_ids: board.category_ids || [],
      tag_names: board.tag_names || [],
      card_style: board.card_style || "detailed",
      show_tags: board.show_tags ?? false,
      show_topic_thumbnail: board.show_topic_thumbnail ?? false,
      require_confirmation: board.require_confirmation ?? false,
      acl: board.acl,
    };
  }

  get isNew() {
    return this.args.model.isNew;
  }

  get slugPlaceholder() {
    const boardName = this.formApi.get("name");

    if (isEmpty(boardName)) {
      return "";
    }

    return slugify(boardName);
  }

  @action
  toggleAdvanced() {
    this.showAdvanced = !this.showAdvanced;
  }

  @action
  onConstraintTypeChange(type, { set }) {
    set("constraint_type", type);
    if (!type) {
      set("category_ids", []);
      set("tag_names", []);
    } else if (type === "categories") {
      set("tag_names", []);
    } else if (type === "tags") {
      set("category_ids", []);
    }
    this._checkConstraints(
      type === "tags" || !type ? [] : null,
      type === "categories" || !type ? [] : null
    );
  }

  @action
  onCategoriesChange(field, categories) {
    const ids = categories?.map((c) => c.id) || [];
    field.set(ids);
    this._checkConstraints(ids, null);
  }

  @action
  onTagsChange(tags, { set }) {
    const names = tags.map((t) => (typeof t === "string" ? t : t.name));
    set("tag_names", names);
    this._checkConstraints(null, names);
  }

  @action
  onRegisterApi(api) {
    this.formApi = api;
  }

  @action
  async save(data) {
    if (this.constraintWarning) {
      this.dialog.confirm({
        message: this.constraintWarning,
        didConfirm: () => this._performSave(data),
      });
      return;
    }

    await this._performSave(data);
  }

  @action
  onDelete() {
    this.args.model.onDelete();
    this.args.closeModal();
  }

  @action
  aclChanged(acl) {
    this.reloadAfterSave = false;
    this.formApi.set("acl", acl);
  }

  @action
  accessLossConfirmed() {
    this.reloadAfterSave = true;
  }

  _checkConstraints(categoryIds, tagNames) {
    if (this.isNew) {
      return;
    }
    cancel(this._constraintCheckTimer);
    this._constraintCheckTimer = discourseDebounce(
      this,
      this._fetchConstraintPreview,
      categoryIds,
      tagNames,
      500
    );
  }

  async _fetchConstraintPreview(categoryIds, tagNames) {
    const boardId = this.args.model.board?.id;
    if (!boardId) {
      return;
    }

    try {
      const result = await ajax(
        `/boards/api/boards/${boardId}/constraint-preview`,
        {
          type: "POST",
          data: {
            category_ids: categoryIds ?? this.formApi?.get("category_ids"),
            tag_names: tagNames ?? this.formApi?.get("tag_names"),
          },
        }
      );
      this.constraintWarning =
        result.cards_to_remove > 0
          ? i18n("boards.manage.constraint_warning", {
              count: result.cards_to_remove,
            })
          : null;
    } catch {
      this.constraintWarning = null;
    }
  }

  async _performSave(data) {
    try {
      const aclEntries = data.acl || [];
      const ownerUserIds = aclEntries
        .filter(
          (entry) => entry.type === "user" && entry.permission === "owner"
        )
        .map((entry) => entry.id);
      const acl = aclEntries.filter((entry) => entry.permission !== "owner");
      const boardData = { ...data, acl };

      if (!this.isNew && this.args.model.board.can_manage_acl_owner) {
        boardData.owner_user_ids = ownerUserIds;
      }

      await this.args.model.onSave(boardData);
      this.args.closeModal({ reloadAfterSave: this.reloadAfterSave });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DModal
      class="discourse-boards-board-settings-modal"
      @closeModal={{@closeModal}}
      @hideHeader={{true}}
      @inline={{@inline}}
    >
      <:body>
        <Form
          @data={{this.formData}}
          @onRegisterApi={{this.onRegisterApi}}
          @onSubmit={{this.save}}
          as |form data|
        >
          <BoardsEditableTitle
            @form={{form}}
            @name="name"
            @onClose={{@closeModal}}
            @placeholder={{i18n "boards.manage.name_placeholder"}}
            @showClose={{true}}
            @title={{i18n "boards.manage.name"}}
          />
          <div class="discourse-boards-board-settings-modal__wrapper">

            <form.Section>
              <form.Field
                @format="max"
                @name="slug"
                @placeholder={{this.slugPlaceholder}}
                @title={{i18n "boards.manage.slug"}}
                @type="input"
                as |field|
              >
                <field.Control />
              </form.Field>
            </form.Section>

            <form.Section>
              <BoardsAccessControlField
                @boardId={{@model.board.id}}
                @canManageOwners={{or
                  this.isNew
                  @model.board.can_manage_acl_owner
                }}
                @description={{i18n "boards.manage.board_access_description"}}
                @form={{form}}
                @isNew={{this.isNew}}
                @onAccessLossConfirmed={{this.accessLossConfirmed}}
                @onChange={{this.aclChanged}}
                @title={{i18n "boards.manage.board_access"}}
              />
            </form.Section>

            <form.Section>
              <form.Field
                @format="max"
                @name="description_raw"
                @title={{i18n "boards.manage.board_description"}}
                @type="composer"
                @validation="length:0,1000"
                as |field|
              >
                <field.Control
                  @forceEditorMode={{USER_OPTION_COMPOSITION_MODES.rich}}
                  @height={{120}}
                />
              </form.Field>
            </form.Section>

            <form.Section>
              <form.Field
                @description={{i18n "boards.manage.constraint_help"}}
                @format="max"
                @name="constraint_type"
                @onSet={{this.onConstraintTypeChange}}
                @title={{i18n "boards.manage.constrain_board_by"}}
                @type="select"
                as |field|
              >
                <field.Control
                  @options={{CONSTRAINT_TYPE_OPTIONS}}
                  @variant="static"
                />
              </form.Field>

              {{#if
                (or
                  (eq data.constraint_type "categories")
                  (eq data.constraint_type "categories_and_tags")
                )
              }}
                <form.Field
                  @format="max"
                  @name="category_ids"
                  @title={{i18n "boards.manage.board_categories_constraint"}}
                  @type="custom"
                  as |field|
                >
                  <field.Control>
                    <DAsyncContent
                      @asyncData={{loadCategories}}
                      @context={{data.category_ids}}
                    >
                      <:content as |categories|>
                        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                        {{#if this.siteSettings.enable_new_select_controls}}
                          <DSelectCategory
                            class="category-selector"
                            @multiple={{true}}
                            @onChange={{fn this.onCategoriesChange field}}
                            @texts={{hash ariaLabel=field.title}}
                            @value={{categories}}
                          />
                        {{else}}
                          <CategorySelector
                            @categories={{categories}}
                            @onChange={{fn this.onCategoriesChange field}}
                          />
                        {{/if}}
                      </:content>
                    </DAsyncContent>
                  </field.Control>
                </form.Field>
              {{/if}}

              {{#if
                (or
                  (eq data.constraint_type "tags")
                  (eq data.constraint_type "categories_and_tags")
                )
              }}
                <form.Field
                  @format="max"
                  @name="tag_names"
                  @onSet={{this.onTagsChange}}
                  @title={{i18n "boards.manage.board_tags_constraint"}}
                  @type="tag-chooser"
                  as |field|
                >
                  <field.Control
                    @allowCreate={{true}}
                    @excludeSynonyms={{true}}
                    @showAllTags={{true}}
                  />
                </form.Field>
              {{/if}}

              {{#if this.constraintWarning}}
                <form.Alert @type="warning">
                  {{this.constraintWarning}}
                </form.Alert>
              {{/if}}
            </form.Section>
            <form.Section>
              <form.Field
                @description={{i18n "boards.manage.card_style_description"}}
                @format="max"
                @name="card_style"
                @title={{i18n "boards.manage.card_style"}}
                @type="select"
                as |field|
              >
                <field.Control
                  @clearMode="never"
                  @options={{CARD_STYLE_OPTIONS}}
                  @variant="static"
                />
              </form.Field>

            </form.Section>

            {{#if this.showAdvanced}}
              <form.Section
                @title={{i18n "boards.manage.advanced_settings"}}
                {{dScrollIntoView true}}
              >

                <form.Field
                  @name="show_tags"
                  @title={{i18n "boards.manage.show_tags"}}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control />
                </form.Field>

                <form.Field
                  @name="show_topic_thumbnail"
                  @title={{i18n "boards.manage.show_topic_thumbnail"}}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control />
                </form.Field>

                <form.Field
                  @name="require_confirmation"
                  @title={{i18n "boards.manage.require_confirmation"}}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control />
                </form.Field>
              </form.Section>
            {{/if}}
          </div>

          <form.Actions>
            <form.Submit
              class="discourse-boards-board-settings-modal__save-board"
            />
            {{#unless this.isNew}}
              <form.Button
                class="btn-danger discourse-boards-board-settings-modal__delete-board"
                @action={{this.onDelete}}
                @label="boards.board.delete_board"
              />
            {{/unless}}

            <AdvancedModeToggle
              class="show-advanced"
              @active={{this.showAdvanced}}
              @onToggle={{this.toggleAdvanced}}
            />
          </form.Actions>
        </Form>

      </:body>
    </DModal>
  </template>
}
