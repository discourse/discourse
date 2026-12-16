import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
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
import MiniTagChooser from "discourse/select-kit/components/mini-tag-chooser";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DModal from "discourse/ui-kit/d-modal";
import dScrollIntoView from "discourse/ui-kit/modifiers/d-scroll-into-view";
import { i18n } from "discourse-i18n";
import { buildDefaultBoardAcl } from "../../lib/boards-access-control.js";
import { loadCategories } from "../../lib/boards-categories.js";
import {
  PRESET_COLUMN_COLORS,
  tagToArray,
} from "../../lib/boards-column-helpers.js";
import { labelText } from "../../lib/boards-labels.js";
import BoardsAccessControlField from "../boards-access-control-field.gjs";
import BoardsEditableTitle from "../boards-editable-title.gjs";

const MAX_LABELS = 20;

function isLastIndex(index, items) {
  return index === items.length - 1;
}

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

    const formData = {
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

    if (this.siteSettings.tagging_enabled) {
      formData.labels = (board.labels || []).map((label) => ({
        tag_name: label.tag_name,
        color: label.color,
        text: label.text || "",
      }));
    }

    return formData;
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
  onLabelTagChange(field, tags) {
    const tag = tags?.[0];
    field.set(typeof tag === "object" ? tag.name : tag || "");
  }

  @action
  validateUniqueLabelTag(name, value, { data, addError }) {
    const tagName = value?.toLowerCase();
    if (!tagName) {
      return;
    }

    const sameTagCount = data.labels.filter(
      (label) => label.tag_name?.toLowerCase() === tagName
    ).length;
    if (sameTagCount > 1) {
      addError(name, {
        title: i18n("boards.manage.labels_tag"),
        message: i18n("boards.manage.labels_duplicate_tag"),
      });
    }
  }

  @action
  addLabel(form, labels) {
    form.addItemToCollection("labels", {
      tag_name: "",
      color: PRESET_COLUMN_COLORS[labels.length % PRESET_COLUMN_COLORS.length],
      text: "",
    });
  }

  @action
  moveLabel(form, labels, index, offset) {
    const moved = [...labels];
    [moved[index], moved[index + offset]] = [
      moved[index + offset],
      moved[index],
    ];
    form.set("labels", moved);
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
                <field.Control as |select|>
                  {{#each CONSTRAINT_TYPE_OPTIONS as |option|}}
                    <select.Option
                      @value={{option.id}}
                    >{{option.name}}</select.Option>
                  {{/each}}
                </field.Control>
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
                        <CategorySelector
                          @categories={{categories}}
                          @onChange={{fn this.onCategoriesChange field}}
                        />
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
                <field.Control as |select|>
                  {{#each CARD_STYLE_OPTIONS as |option|}}
                    <select.Option
                      @value={{option.id}}
                    >{{option.name}}</select.Option>
                  {{/each}}
                </field.Control>
              </form.Field>

            </form.Section>

            {{#if this.siteSettings.tagging_enabled}}
              <form.Section
                class="discourse-boards-board-settings-modal__labels"
                @subtitle={{i18n "boards.manage.labels_description"}}
                @title={{i18n "boards.manage.labels"}}
              >

                <form.Collection
                  class="discourse-boards-label-settings"
                  @name="labels"
                  @tagName="ol"
                  as |collection index item|
                >
                  <li class="discourse-boards-label-settings__row">
                    <collection.Field
                      class="discourse-boards-label-settings__tag"
                      @name="tag_name"
                      @title={{i18n "boards.manage.labels_tag"}}
                      @type="custom"
                      @validate={{this.validateUniqueLabelTag}}
                      @validation="required"
                      as |field|
                    >
                      <field.Control>
                        <MiniTagChooser
                          @onChange={{fn this.onLabelTagChange field}}
                          @options={{hash
                            maximum=1
                            excludeSynonyms=true
                            allowAny=false
                          }}
                          @value={{tagToArray item.tag_name}}
                        />
                      </field.Control>
                    </collection.Field>

                    <collection.Field
                      class="discourse-boards-label-settings__text"
                      @name="text"
                      @title={{i18n "boards.manage.labels_text"}}
                      @type="input"
                      @validation="length:0,30"
                      as |field|
                    >
                      <field.Control placeholder={{item.tag_name}} />
                    </collection.Field>

                    <div class="discourse-boards-label-settings__actions">
                      <form.Button
                        class="btn-flat discourse-boards-label-settings__move-up"
                        @action={{fn this.moveLabel form data.labels index -1}}
                        @disabled={{eq index 0}}
                        @icon="arrow-up"
                        @translatedAriaLabel={{i18n
                          "boards.manage.labels_move_up"
                          label=(labelText item)
                        }}
                      />
                      <form.Button
                        class="btn-flat discourse-boards-label-settings__move-down"
                        @action={{fn this.moveLabel form data.labels index 1}}
                        @disabled={{isLastIndex index data.labels}}
                        @icon="arrow-down"
                        @translatedAriaLabel={{i18n
                          "boards.manage.labels_move_down"
                          label=(labelText item)
                        }}
                      />
                      <form.Button
                        class="btn-flat discourse-boards-label-settings__remove"
                        @action={{fn collection.remove index}}
                        @icon="trash-can"
                        @translatedAriaLabel={{i18n
                          "boards.manage.labels_remove"
                          label=(labelText item)
                        }}
                      />
                    </div>

                    <collection.Field
                      class="discourse-boards-label-settings__color"
                      @name="color"
                      @title={{i18n "boards.manage.labels_color"}}
                      @type="color"
                      @validation="required"
                      as |field|
                    >
                      <field.Control
                        @collapseSwatches={{true}}
                        @colors={{PRESET_COLUMN_COLORS}}
                      />
                    </collection.Field>
                  </li>
                </form.Collection>

                {{#if (lt data.labels.length MAX_LABELS)}}
                  <form.Button
                    class="discourse-boards-label-settings__add"
                    @action={{fn this.addLabel form data.labels}}
                    @icon="plus"
                    @label="boards.manage.labels_add"
                  />
                {{/if}}
              </form.Section>
            {{/if}}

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
