import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { dasherize } from "@ember/string";
import NewFeatureDetails from "discourse/admin/components/dashboard-new-feature-details";
import NewFeatureModal from "discourse/admin/components/modal/new-feature";
import { i18n } from "discourse-i18n";

// One of What's new's rows, laid out like Upcoming changes' (d-table), its
// screenshot a thumbnail that opens larger in a modal.
export default class DashboardNewFeatureItem extends Component {
  @service modal;

  get identifier() {
    if (this.args.item.upcoming_change_setting_name) {
      return `upcoming-change-${this.args.item.upcoming_change_setting_name}`;
    }

    return this.args.item.title
      ? dasherize(this.args.item.title).toLowerCase()
      : null;
  }

  @action
  showScreenshot() {
    this.modal.show(NewFeatureModal, { model: { item: this.args.item } });
  }

  <template>
    <tr class="d-table__row admin-new-feature-item" id={{this.identifier}}>
      <td class="d-table__cell --overview">
        <h3 class="d-table__overview-name">
          {{#if @item.emoji}}
            <span
              aria-hidden="true"
              class="admin-new-feature-item__new-feature-emoji"
            >{{@item.emoji}}</span>
          {{/if}}
          {{@item.title}}
        </h3>
        <NewFeatureDetails @item={{@item}} />
      </td>
      <td class="d-table__cell admin-new-feature-item__screenshot-cell">
        {{#if @item.screenshot_url}}
          <button
            aria-label={{i18n
              "admin.dashboard.new_features.view_screenshot"
              title=@item.title
            }}
            class="btn-transparent admin-new-feature-item__screenshot"
            type="button"
            {{on "click" this.showScreenshot}}
          >
            <img alt="" loading="lazy" src={{@item.screenshot_url}} />
          </button>
        {{/if}}
      </td>
    </tr>
  </template>
}
