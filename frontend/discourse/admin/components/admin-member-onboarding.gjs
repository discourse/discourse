import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import MemberOnboardingChecklist from "discourse/components/member-onboarding-checklist";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import { i18n } from "discourse-i18n";

const ItemSummary = <template>
  <div class="admin-member-onboarding__item">
    <strong class="admin-member-onboarding__item-title">{{@item.title}}</strong>
    {{#if @item.description}}
      <p
        class="admin-member-onboarding__item-description"
      >{{@item.description}}</p>
    {{/if}}
  </div>
</template>;

export default class AdminMemberOnboarding extends Component {
  @service dialog;
  @service toasts;

  @action
  addSuggestion(item) {
    return this.#save([...this.args.configuration.items, item]);
  }

  @action
  moveItem(move) {
    if (!this.args.configuration.saving) {
      this.#save(move.proposedToItems, { optimistic: true });
    }
  }

  @action
  async removeItem(item) {
    const { configuration } = this.args;
    const confirmed =
      configuration.isUnmodifiedSuggestion(item) ||
      (await this.dialog.deleteConfirm({
        message: i18n("admin.config.member_onboarding.remove_confirm", {
          title: item.title,
        }),
      }));
    if (confirmed) {
      await this.#save(
        configuration.items.filter((existing) => existing.id !== item.id)
      );
    }
  }

  @action
  updatePreview(change) {
    return this.args.configuration.updatePreview(change);
  }

  @action
  resetPreview() {
    this.args.configuration.resetPreview();
  }

  itemLabel(item) {
    return item.title;
  }

  async #save(items, options) {
    try {
      await this.args.configuration.save(items, options);
      this.toasts.success({
        key: "member-onboarding-checklist-saved",
        duration: "short",
        data: { message: i18n("admin.config.member_onboarding.saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <div class="admin-member-onboarding" ...attributes>
      <div class="admin-member-onboarding__configuration">
        <AdminConfigAreaCard
          class="admin-member-onboarding__items"
          @description="admin.config.member_onboarding.description"
          @heading="admin.config.member_onboarding.items"
        >
          <:content>
            {{#if @configuration.items.length}}
              <DReorderableList
                @items={{@configuration.items}}
                @key="id"
                @label={{this.itemLabel}}
                @onMove={{this.moveItem}}
                @onRemove={{this.removeItem}}
                @rowClass="admin-member-onboarding__row"
              >
                <:row as |item|>
                  <ItemSummary @item={{item}} />
                  <DButton
                    class="btn-default admin-member-onboarding__row-action"
                    @label="edit"
                    @route="adminConfig.memberOnboarding.edit"
                    @routeModels={{item.id}}
                  />
                </:row>
              </DReorderableList>
            {{else}}
              <AdminConfigAreaEmptyList
                @ctaLabel="admin.config.member_onboarding.add_item"
                @ctaRoute="adminConfig.memberOnboarding.new"
                @emptyLabel="admin.config.member_onboarding.empty"
              />
            {{/if}}
          </:content>
        </AdminConfigAreaCard>
        <AdminConfigAreaCard
          class="admin-member-onboarding__suggestions"
          @description="admin.config.member_onboarding.suggestions_description"
          @heading="admin.config.member_onboarding.suggestions"
        >
          <:content>
            <ul class="admin-member-onboarding__list">
              {{#each @configuration.suggestions key="id" as |item|}}
                <li
                  class="admin-member-onboarding__row admin-member-onboarding__suggestion"
                >
                  <ItemSummary @item={{item}} />
                  <DButton
                    class="btn-default admin-member-onboarding__row-action"
                    @action={{fn this.addSuggestion item}}
                    @disabled={{or @configuration.saving @configuration.full}}
                    @label="admin.config.member_onboarding.add_suggestion"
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
        <:headerAction>
          <DButton
            class="btn-default btn-small"
            @action={{this.resetPreview}}
            @label="admin.config.member_onboarding.reset_preview"
          />
        </:headerAction>
        <:content>
          <MemberOnboardingChecklist
            @checklist={{@configuration.previewChecklist}}
            @onChange={{this.updatePreview}}
            @openLinksInNewTab={{true}}
          />
        </:content>
      </AdminConfigAreaCard>
    </div>
  </template>
}
