import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import {
  askAdminToEnablePluginText,
  availableCategoryType,
  showAskAdminMessage,
  unavailableBadgeText,
} from "discourse/lib/category-type-utils";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dEmoji from "discourse/ui-kit/helpers/d-emoji";
import icon from "discourse/ui-kit/helpers/d-icon";
import CategoryTypeChooserService from "discourse/services/category-type-chooser";
import ComposerService from "discourse/services/composer";

export default class CategoryTypeCards extends Component {
  @service(() => CategoryTypeChooserService) categoryTypeChooser;
  @service(() => ComposerService) composer;
  @service router;

  get sortedTypes() {
    return [...this.args.types].sort(
      (a, b) =>
        Number(b.available) - Number(a.available) ||
        a.name.localeCompare(b.name)
    );
  }

  @action
  selectType(type) {
    this.categoryTypeChooser.choose(type, this.args.counts[type.id]);
    this.router.transitionTo("newCategory.tabs", "general");
  }

  @action
  messageAdmin(type) {
    this.composer.openNewMessage({
      recipients: type.contact_admin_username,
      topicTitle: type.required_plugin,
    });
  }

  <template>
    <div class="category-type-cards">
      <div class="category-type-cards__list">
        {{#each this.sortedTypes as |type|}}
          <div
            class={{dConcatClass
              "category-type-cards__card"
              (unless (availableCategoryType type) "--unavailable")
              (concat "--category-type-" type.id)
            }}
          >
            <button
              class="category-type-cards__card-select"
              disabled={{unless (availableCategoryType type) true}}
              type="button"
              {{on "click" (fn this.selectType type)}}
            >
              <span class="category-type-cards__card-icon">
                {{#if type.svg_icon}}
                  {{icon type.svg_icon}}
                {{else}}
                  {{dEmoji type.icon alt="" skipTitle=true}}
                {{/if}}
              </span>
              <span class="category-type-cards__card-name">
                {{type.name}}
              </span>
              {{#if type.description}}
                <span class="category-type-cards__card-description">
                  {{type.description}}
                </span>
              {{/if}}
              <span class="category-type-cards__card-chevron">
                {{icon "chevron-right"}}
              </span>
            </button>
            {{#unless (availableCategoryType type)}}
              <span class="category-type-cards__card-badge">
                <PluginOutlet
                  @name="category-type-card-top-right-corner"
                  @outletArgs={{lazyHash type=type}}
                >
                  {{unavailableBadgeText type}}
                </PluginOutlet>
              </span>
            {{/unless}}
            <div class="category-type-cards__card-bottom">

              <PluginOutlet
                @name="category-type-card-bottom"
                @outletArgs={{lazyHash type=type}}
              >
                {{#if (showAskAdminMessage type)}}
                  <button
                    class="btn category-type-cards__ask-admin-message"
                    type="button"
                    {{on "click" (fn this.messageAdmin type)}}
                  >
                    <span class="category-type-cards__ask-admin-message-text">
                      {{icon "envelope"}}
                      {{askAdminToEnablePluginText type}}
                    </span>
                    <span class="category-type-cards__ask-admin-message-link">
                      {{icon "arrow-right"}}
                    </span>
                  </button>
                {{/if}}
              </PluginOutlet>
            </div>
          </div>
        {{/each}}
      </div>
    </div>
  </template>
}
