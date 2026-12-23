import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import AdvancedModeToggle from "discourse/components/advanced-mode-toggle";
import Form from "discourse/components/form";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { isValidHex, normalizeHex } from "discourse/lib/color-transformations";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import discourseDebounce from "discourse/lib/debounce";
import { slugify } from "discourse/lib/utilities";
import CategorySelector from "discourse/select-kit/components/category-selector";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DModal from "discourse/ui-kit/d-modal";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import dScrollIntoView from "discourse/ui-kit/modifiers/d-scroll-into-view";
import { i18n } from "discourse-i18n";
import { buildDefaultBoardAcl } from "../../lib/boards-access-control.js";
import { loadCategories } from "../../lib/boards-categories.js";
import { PRESET_COLUMN_COLORS } from "../../lib/boards-column-helpers.js";
import { labelColorStyle, labelText } from "../../lib/boards-labels.js";
import BoardsAccessControlField from "../boards-access-control-field.gjs";
import BoardsEditableTitle from "../boards-editable-title.gjs";
import BoardsLabelTagChooser from "../boards-label-tag-chooser.js";

const MAX_LABELS = 20;
const MAX_LABEL_TEXT_LENGTH = 30;
const LABEL_FIELDS = ["tag_name", "color", "text"];
const INDEX_KEY = "@index";

function labelName(label) {
  return labelText(label) || i18n("boards.manage.labels_new");
}

function colorButtonLabel(label) {
  return i18n("boards.manage.labels_choose_color", {
    label: labelName(label),
    color: label.color ? `#${label.color}` : "",
  });
}

function tagPickerLabel(tagName) {
  return tagName
    ? i18n("boards.manage.labels_tag_selected", { tag: tagName })
    : i18n("boards.manage.labels_pick_tag");
}

function numberedTitle(title, fieldName) {
  const index = Number(fieldName.split(".")[1]);
  return `${title} #${index + 1}`;
}

function otherLabels(labels, index) {
  return labels.filter((_, otherIndex) => otherIndex !== index);
}

function otherTagIds(labels, index) {
  return otherLabels(labels, index)
    .map((label) => label.tag_id)
    .filter(Boolean);
}

function selectedTags(label) {
  return label.tag_name ? [{ id: label.tag_id, name: label.tag_name }] : [];
}

function labelsPayload(labels) {
  return labels.map(({ tag_id, color, text }) => ({
    tag_id,
    color,
    text: text || "",
  }));
}

function usedColors(labels) {
  return labels
    .map((label) => label.color)
    .filter((color) => isValidHex(color))
    .map((color) => normalizeHex(color).toUpperCase());
}

function otherColors(labels, index) {
  return usedColors(otherLabels(labels, index));
}

function nextLabelColor(labels) {
  const used = usedColors(labels);
  return (
    PRESET_COLUMN_COLORS.find((color) => !used.includes(color)) ??
    PRESET_COLUMN_COLORS[labels.length % PRESET_COLUMN_COLORS.length]
  );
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
  @service a11y;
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
        tag_id: label.tag_id,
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
  onLabelTagChange(field, index, tags) {
    const tag = tags?.[0];
    this.formApi.set(`labels.${index}.tag_id`, tag?.id ?? null);
    field.set(tag?.name ?? "");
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
        title: numberedTitle(i18n("boards.manage.labels_tag"), name),
        message: i18n("boards.manage.labels_duplicate_tag"),
      });
    }
  }

  @action
  addLabel(form, labels) {
    form.addItemToCollection("labels", {
      tag_id: null,
      tag_name: "",
      color: nextLabelColor(labels),
      text: "",
    });
  }

  @action
  validateLabelColor(name, value, { addError }) {
    if (value && !isValidHex(value)) {
      addError(name, {
        title: numberedTitle(i18n("boards.manage.labels_color"), name),
        message: i18n("boards.manage.labels_invalid_color"),
      });
    }
  }

  @action
  reorderLabels(move) {
    this.replaceLabels([...move.proposedToItems]);
  }

  @action
  removeLabel(label, index) {
    const removedName = labelName(label);
    const remainingLabels = otherLabels(this.formApi.get("labels"), index);
    this.replaceLabels(remainingLabels);

    if (remainingLabels.length === 0) {
      this.a11y.announce(i18n("reorder.removed", { label: removedName }));
      schedule("afterRender", () =>
        document.querySelector(".discourse-boards-label-settings__add")?.focus()
      );
    }
  }

  replaceLabels(labels) {
    this.formApi.get("labels").forEach((_, index) => {
      LABEL_FIELDS.forEach((field) =>
        this.formApi.removeError(`labels.${index}.${field}`)
      );
    });
    this.formApi.set("labels", labels);
  }

  labelsChanged(labels) {
    if (this.isNew) {
      return labels.length > 0;
    }

    return (
      JSON.stringify(labelsPayload(labels)) !==
      JSON.stringify(labelsPayload(this.formData.labels))
    );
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
      const { labels, ...settings } = data;
      const boardData = { ...settings, acl };

      if (labels && this.labelsChanged(labels)) {
        boardData.labels = labelsPayload(labels);
      }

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

                {{#if data.labels.length}}
                  <div class="discourse-boards-label-settings__wrapper">
                    <div
                      aria-hidden="true"
                      class="discourse-boards-label-settings__titles"
                    >
                      <span
                        class="discourse-boards-label-settings__color"
                      >{{i18n "boards.manage.labels_color"}}</span>
                      <span class="discourse-boards-label-settings__tag">{{i18n
                          "boards.manage.labels_tag"
                        }}</span>
                      <span class="discourse-boards-label-settings__text">{{i18n
                          "boards.manage.labels_text_optional"
                        }}</span>
                    </div>

                    <DReorderableList
                      class="discourse-boards-label-settings"
                      @controls="manual"
                      @items={{data.labels}}
                      @key={{INDEX_KEY}}
                      @label={{labelName}}
                      @onMove={{this.reorderLabels}}
                      @onRemove={{this.removeLabel}}
                      @removeIcon="trash-can"
                      @rowClass="discourse-boards-label-settings__row"
                      @tag="ol"
                    >
                      <:row as |item controls|>
                        <form.Object
                          class="discourse-boards-label-settings__fields"
                          @name={{concat "labels." controls.index}}
                          as |row|
                        >
                          {{#if controls.handle}}
                            <controls.handle
                              class="discourse-boards-label-settings__handle"
                            />
                          {{/if}}

                          <row.Field
                            class="discourse-boards-label-settings__color"
                            @collectionIndex={{controls.index}}
                            @name="color"
                            @showTitle={{false}}
                            @title={{i18n "boards.manage.labels_color"}}
                            @type="color"
                            @validate={{this.validateLabelColor}}
                            @validation="required"
                            as |field|
                          >
                            <DMenu
                              aria-describedby={{field.describedBy}}
                              class="discourse-boards-label-settings__color-button"
                              style={{labelColorStyle item.color}}
                              @ariaLabel={{colorButtonLabel item}}
                              @identifier="boards-label-color"
                              @modalForMobile={{true}}
                            >
                              <:content>
                                <field.Control
                                  aria-label={{i18n
                                    "boards.manage.labels_color"
                                  }}
                                  @colors={{PRESET_COLUMN_COLORS}}
                                  @usedColors={{otherColors
                                    data.labels
                                    controls.index
                                  }}
                                />
                              </:content>
                            </DMenu>
                          </row.Field>

                          <row.Field
                            class="discourse-boards-label-settings__tag"
                            @collectionIndex={{controls.index}}
                            @name="tag_name"
                            @showTitle={{false}}
                            @title={{i18n "boards.manage.labels_tag"}}
                            @type="custom"
                            @validate={{this.validateUniqueLabelTag}}
                            @validation="required"
                            as |field|
                          >
                            <field.Control>
                              <BoardsLabelTagChooser
                                @excludedTagIds={{otherTagIds
                                  data.labels
                                  controls.index
                                }}
                                @onChange={{fn
                                  this.onLabelTagChange
                                  field
                                  controls.index
                                }}
                                @options={{hash
                                  allowAny=false
                                  headerAriaLabel=(tagPickerLabel item.tag_name)
                                  maximum=1
                                }}
                                @value={{selectedTags item}}
                              />
                            </field.Control>
                          </row.Field>

                          <row.Field
                            class="discourse-boards-label-settings__text"
                            @collectionIndex={{controls.index}}
                            @name="text"
                            @showTitle={{false}}
                            @title={{i18n "boards.manage.labels_text"}}
                            @type="input"
                            as |field|
                          >
                            <field.Control
                              aria-label={{i18n
                                "boards.manage.labels_text_optional"
                              }}
                              maxlength={{MAX_LABEL_TEXT_LENGTH}}
                              placeholder={{item.tag_name}}
                            />
                          </row.Field>

                          {{#if controls.remove}}
                            <controls.remove
                              class="discourse-boards-label-settings__remove"
                            />
                          {{/if}}
                        </form.Object>
                      </:row>
                    </DReorderableList>
                  </div>
                {{/if}}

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
