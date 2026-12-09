import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import MemberOnboardingItemModal from "discourse/admin/components/modal/member-onboarding-item";
import MemberOnboardingChecklist from "discourse/components/member-onboarding-checklist";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import { i18n } from "discourse-i18n";

const EMPTY_PREVIEW = { completed_ids: [], minimized: false, dismissed: false };

const ItemSummary = <template>
  <div class="admin-member-onboarding__item">
    <strong class="admin-member-onboarding__item-title">{{@item.title}}</strong>
    <p>{{@item.description}}</p>
  </div>
</template>;

export default class AdminMemberOnboarding extends Component {
  @service dialog;
  @service modal;
  @service toasts;

  @tracked editing = null;
  @tracked saved = null;
  @tracked saving = false;
  @tracked preview = EMPTY_PREVIEW;

  get suggestions() {
    return this.configuration.suggestions;
  }

  get configuration() {
    return this.saved ?? this.args.model;
  }

  get items() {
    return this.configuration.items;
  }

  get locked() {
    return this.saving || Boolean(this.editing);
  }

  get previewChecklist() {
    return {
      ...this.preview,
      items: this.items,
      completed_ids: this.preview.completed_ids.filter((id) =>
        this.items.some((item) => item.id === id)
      ),
    };
  }

  @action
  addItem() {
    this.#openEditor(
      {
        title: "",
        description: "",
        link_type: "custom",
        url: "",
        button_text: "",
      },
      "admin.config.member_onboarding.add_item"
    );
  }

  @action
  async addSuggestion(item) {
    if (await this.#save([...this.items, item])) {
      this.preview = {
        ...this.preview,
        completed_ids: this.preview.completed_ids.filter(
          (id) => id !== item.id
        ),
      };
    }
  }

  @action
  editItem(item) {
    this.#openEditor({ ...item }, "admin.config.member_onboarding.edit_item");
  }

  @action
  async saveItem(item) {
    const items = this.items.some((existing) => existing.id === item.id)
      ? this.items.map((existing) =>
          existing.id === item.id ? item : existing
        )
      : [...this.items, item];
    return this.#save(items);
  }

  @action
  moveItem(move) {
    const previous = this.configuration;
    this.saved = { ...previous, items: move.proposedToItems };
    this.#save(move.proposedToItems, previous);
  }

  @action
  async removeItem(item) {
    const confirmed =
      this.configuration.unmodified_seed_ids.includes(item.id) ||
      (await this.dialog.yesNoConfirm({
        message: i18n("admin.config.member_onboarding.remove_confirm", {
          title: item.title,
        }),
      }));
    if (confirmed) {
      await this.#save(
        this.items.filter((existing) => existing.id !== item.id)
      );
    }
  }

  @action
  updatePreview({ item_id, completed, ...state }) {
    const { completed_ids, minimized, dismissed } = this.previewChecklist;
    const remaining = completed_ids.filter((id) => id !== item_id);
    const checked = completed ? [...remaining, item_id] : remaining;
    this.preview = {
      minimized,
      dismissed:
        dismissed || (completed && checked.length === this.items.length),
      ...state,
      completed_ids: checked,
    };
    return this.previewChecklist;
  }

  @action
  resetPreview() {
    this.preview = EMPTY_PREVIEW;
  }

  itemLabel(item) {
    return item.title;
  }

  async #openEditor(item, title) {
    this.editing = item;
    await this.modal.show(MemberOnboardingItemModal, {
      model: { item, title, onSave: this.saveItem },
    });
    this.editing = null;
  }

  async #save(items, previous = this.configuration) {
    this.saving = true;
    try {
      this.saved = await ajax("/admin/config/member-onboarding.json", {
        type: "PUT",
        data: JSON.stringify({ items, revision: previous.revision }),
        contentType: "application/json",
      });
      this.toasts.success({
        key: "member-onboarding-checklist-saved",
        duration: "short",
        data: { message: i18n("admin.config.member_onboarding.saved") },
      });
      return true;
    } catch (error) {
      this.saved = previous;
      popupAjaxError(error);
      return false;
    } finally {
      this.saving = false;
    }
  }

  <template>
    <div class="admin-member-onboarding" ...attributes>
      <DPageSubheader
        @descriptionLabel={{i18n "admin.config.member_onboarding.description"}}
        @titleLabel={{i18n "admin.config.member_onboarding.title"}}
      >
        <:actions as |actions|>
          <actions.Primary
            @action={{this.addItem}}
            @disabled={{this.locked}}
            @label="admin.config.member_onboarding.add_item"
          />
        </:actions>
      </DPageSubheader>
      <div class="admin-member-onboarding__columns">
        <div class="admin-member-onboarding__configuration">
          <AdminConfigAreaCard
            class="admin-member-onboarding__items"
            @heading="admin.config.member_onboarding.items"
          >
            <:content>
              {{#if this.items.length}}
                <DReorderableList
                  @disabled={{this.locked}}
                  @items={{this.items}}
                  @key="id"
                  @label={{this.itemLabel}}
                  @onMove={{this.moveItem}}
                  @onRemove={{this.removeItem}}
                  @rowClass="admin-member-onboarding__row"
                >
                  <:row as |item|>
                    <ItemSummary @item={{item}} />
                    <DButton
                      class="btn-default"
                      @action={{fn this.editItem item}}
                      @disabled={{this.locked}}
                      @label="edit"
                    />
                  </:row>
                </DReorderableList>
              {{else}}
                <p>{{i18n "admin.config.member_onboarding.empty"}}</p>
              {{/if}}
            </:content>
          </AdminConfigAreaCard>
          <AdminConfigAreaCard
            class="admin-member-onboarding__suggestions"
            @heading="admin.config.member_onboarding.suggestions"
          >
            <:content>
              <p>{{i18n
                  "admin.config.member_onboarding.suggestions_description"
                }}</p>
              <ul class="admin-member-onboarding__list">
                {{#each this.suggestions key="id" as |item|}}
                  <li
                    class="admin-member-onboarding__row admin-member-onboarding__suggestion"
                  >
                    <ItemSummary @item={{item}} />
                    <DButton
                      class="btn-default"
                      @action={{fn this.addSuggestion item}}
                      @disabled={{this.locked}}
                      @label="admin.config.member_onboarding.add"
                    />
                  </li>
                {{else}}
                  <li>{{i18n
                      "admin.config.member_onboarding.suggestions_empty"
                    }}</li>
                {{/each}}
              </ul>
            </:content>
          </AdminConfigAreaCard>
        </div>
        <AdminConfigAreaCard
          class="admin-member-onboarding__preview"
          @heading="admin.config.member_onboarding.preview"
        >
          <:content>
            <DButton
              class="btn-default admin-member-onboarding__reset-preview"
              @action={{this.resetPreview}}
              @label="admin.config.member_onboarding.reset_preview"
            />
            <MemberOnboardingChecklist
              @checklist={{this.previewChecklist}}
              @onChange={{this.updatePreview}}
              @openLinksInNewTab={{true}}
            />
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </template>
}
