import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import Category from "discourse/models/category";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import ManagedCategoryChooser from "./managed-category-chooser.js";

/**
 * Picks one of the categories in which the current user may create channels
 * without being staff. Takes the FormKit field it controls as `@field`.
 */
export default class ChatManagedCategorySelect extends Component {
  @service chatGuardian;
  @service siteSettings;

  @tracked categories = null;

  constructor() {
    super(...arguments);
    this.#loadCategories();
  }

  get disabled() {
    return this.args.field.disabled || !this.categories;
  }

  async #loadCategories() {
    const ids = this.chatGuardian.managedCategoryIds;

    try {
      let loaded = await Category.asyncFindByIds(ids);

      // Category.list() leaves out categories whose ancestors aren't loaded.
      while (loaded.length) {
        const parentIds = loaded
          .map((category) => category.parent_category_id)
          .filter(Boolean);
        loaded = parentIds.length
          ? await Category.asyncFindByIds([...new Set(parentIds)])
          : [];
      }

      this.categories = Category.list().filter(({ id }) => ids.includes(id));
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        @describedBy={{@field.describedBy}}
        @disabled={{this.disabled}}
        @id={{@field.id}}
        @identifier="chat-managed-category"
        @invalid={{if @field.error true false}}
        @onChange={{@field.set}}
        @options={{if this.categories this.categories (array)}}
        @texts={{hash
          ariaLabel=@field.title
          placeholder=(i18n "chat.create_channel.choose_category.none")
        }}
        @value={{@field.value}}
      >
        <:option as |option|>
          {{dCategoryBadge
            option.record
            ancestors=option.record.predecessors
            hideParent=true
          }}
        </:option>
        <:selection as |option|>
          {{dCategoryBadge
            option.record
            ancestors=option.record.predecessors
            hideParent=true
          }}
        </:selection>
      </DSelect>
    {{else}}
      <ManagedCategoryChooser
        @categories={{if this.categories this.categories (array)}}
        @onChange={{@field.set}}
        @options={{hash
          disabled=this.disabled
          none="chat.create_channel.choose_category.none"
        }}
        @value={{@field.value}}
      />
    {{/if}}
  </template>
}
