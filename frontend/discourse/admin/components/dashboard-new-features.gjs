import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { schedule } from "@ember/runloop";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import DashboardNewFeatureItem from "discourse/admin/components/dashboard-new-feature-item";
import { newFeatureDate } from "discourse/admin/lib/new-feature-date";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import discourseLater from "discourse/lib/later";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

export default class DashboardNewFeatures extends Component {
  @tracked newFeatures = {};
  @tracked isLoading = true;
  @tracked feedError = false;

  hasScrolledToTarget = false;

  constructor() {
    super(...arguments);
    this.args.onCheckForFeatures(this.loadNewFeatures);
  }

  get groupedNewFeatures() {
    return Object.keys(this.newFeatures)
      .map((date) => {
        const visibleFeatures = this.newFeatures[date];

        if (visibleFeatures.length === 0) {
          return null;
        }

        return {
          date: moment.utc(date).format("MMMM YYYY"),
          features: visibleFeatures,
        };
      })
      .filter((item) => item != null);
  }

  get emptyLabel() {
    if (this.feedError) {
      return i18n("admin.dashboard.new_features.no_new_features_error", {
        url: "https://releases.discourse.org/",
      });
    }

    if (this.groupedNewFeatures.length === 0) {
      return i18n("admin.dashboard.new_features.no_new_features_found", {
        url: "https://releases.discourse.org/",
      });
    }

    return "";
  }

  @bind
  async loadNewFeatures(opts = {}) {
    opts.forceRefresh ||= false;
    this.isLoading = true;
    this.feedError = false;

    try {
      const json = await ajax(
        "/admin/whats-new.json?force_refresh=" + opts.forceRefresh
      );

      if (!json.new_features) {
        return;
      }

      this.newFeatures = json.new_features.reduce((acc, feature) => {
        const key = newFeatureDate(feature).format("YYYY-MM");
        acc[key] = acc[key] || [];
        acc[key].push(feature);
        return acc;
      }, {});
    } catch (err) {
      this.newFeatures = {};
      this.feedError = true;
      popupAjaxError(err);
    } finally {
      this.isLoading = false;
      this.scrollToTarget();
    }
  }

  // When arriving from an "automatically enabled" notification for a change that
  // has since become permanent, scroll to (and briefly highlight) its card. The
  // features load asynchronously, so this runs after they've rendered.
  scrollToTarget() {
    const scrollTo = this.args.scrollTo;
    if (!scrollTo || this.hasScrolledToTarget) {
      return;
    }

    schedule("afterRender", () => {
      const element = document.getElementById(`upcoming-change-${scrollTo}`);
      if (!element) {
        return;
      }

      this.hasScrolledToTarget = true;
      element.scrollIntoView({ block: "center", behavior: "smooth" });
      element.classList.add("--highlighted");
      discourseLater(() => element.classList.remove("--highlighted"), 2000);
    });
  }

  <template>
    <div class="admin-new-features" {{didInsert this.loadNewFeatures}}>
      <DConditionalLoadingSpinner @condition={{this.isLoading}}>
        {{#each this.groupedNewFeatures as |groupedFeatures|}}
          <section
            class="admin-new-features__group"
            data-new-features-group={{groupedFeatures.date}}
          >
            <h2 class="admin-new-features__month">{{groupedFeatures.date}}</h2>
            <table class="d-table admin-new-features__table">
              <tbody class="d-table__body">
                {{#each groupedFeatures.features as |feature|}}
                  <DashboardNewFeatureItem @item={{feature}} />
                {{/each}}
              </tbody>
            </table>
          </section>
        {{else}}
          <AdminConfigAreaEmptyList @emptyLabelTranslated={{this.emptyLabel}} />
        {{/each}}
      </DConditionalLoadingSpinner>
    </div>
  </template>
}
