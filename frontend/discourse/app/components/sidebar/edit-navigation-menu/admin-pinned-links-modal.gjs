import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { trackedSet } from "@ember/reactive/collections";
import { service } from "@ember/service";
import {
  DEFAULT_PINNED,
  pinnableLinks,
} from "discourse/lib/sidebar/admin-new-navigation";
import { has } from "discourse/truth-helpers";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import EditNavigationMenuModal from "./modal.gjs";

// Spike: pick the links in the admin sidebar's Pinned section.
export default class SidebarEditNavigationMenuAdminPinnedLinksModal extends Component {
  @service adminPinnedLinks;

  @tracked filter = "";
  @tracked show = "all";
  @tracked selected = trackedSet(this.adminPinnedLinks.names);

  get links() {
    return pinnableLinks().filter(
      (link) =>
        link.text.toLowerCase().includes(this.filter) &&
        (this.show === "all" ||
          (this.show === "selected") === this.selected.has(link.name))
    );
  }

  @action
  onFilterInput(filter) {
    this.filter = filter.toLowerCase();
  }

  @action
  showOnly(show) {
    this.show = show;
  }

  @action
  deselectAll() {
    this.selected.clear();
  }

  @action
  resetToDefaults() {
    this.selected = trackedSet(DEFAULT_PINNED);
  }

  @action
  toggle(name) {
    if (this.selected.has(name)) {
      this.selected.delete(name);
    } else {
      this.selected.add(name);
    }
  }

  @action
  save() {
    this.adminPinnedLinks.save(
      pinnableLinks()
        .map((link) => link.name)
        .filter((name) => this.selected.has(name))
    );
    this.args.closeModal();
  }

  <template>
    <EditNavigationMenuModal
      class="sidebar__edit-navigation-menu__admin-pinned-links-modal"
      @closeModal={{@closeModal}}
      @deselectAll={{this.deselectAll}}
      @deselectAllText={{i18n "admin.new_navigation.pinned_modal.subtitle"}}
      @filterSelected={{fn this.showOnly "selected"}}
      @filterUnselected={{fn this.showOnly "unselected"}}
      @inline={{@inline}}
      @inputFilterPlaceholder={{i18n
        "admin.new_navigation.pinned_modal.filter_placeholder"
      }}
      @onFilterInput={{this.onFilterInput}}
      @resetFilter={{fn this.showOnly "all"}}
      @resetToDefaults={{this.resetToDefaults}}
      @save={{this.save}}
      @showResetDefaultsButton={{true}}
      @title="admin.new_navigation.pinned_modal.title"
    >
      <form class="sidebar-admin-pinned-form">
        {{#each this.links as |link|}}
          <div class="sidebar-admin-pinned-form__link" data-link={{link.name}}>
            <input
              checked={{has this.selected link.name}}
              class="sidebar-admin-pinned-form__input"
              id={{concat "sidebar-admin-pinned-form__input--" link.name}}
              type="checkbox"
              {{on "click" (fn this.toggle link.name)}}
            />
            <label
              class="sidebar-admin-pinned-form__label"
              for={{concat "sidebar-admin-pinned-form__input--" link.name}}
            >
              {{dIcon link.icon class="sidebar-admin-pinned-form__icon"}}
              {{link.text}}
            </label>
          </div>
        {{else}}
          <p class="sidebar-admin-pinned-form__empty">
            {{i18n "admin.new_navigation.pinned_modal.no_links"}}
          </p>
        {{/each}}
      </form>
    </EditNavigationMenuModal>
  </template>
}
