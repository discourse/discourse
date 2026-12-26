import { newFeatureDate } from "discourse/admin/lib/new-feature-date";
import DCookText from "discourse/ui-kit/d-cook-text";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const releasedOn = (item) =>
  newFeatureDate(item).format(i18n("dates.long_date_with_year_without_time"));

// What a new feature is, when it was released and where to read more: in its
// row and under its screenshot. The block adds links.
const DashboardNewFeatureDetails = <template>
  <div class="admin-new-feature-details">
    <DCookText
      class="admin-new-feature-details__description"
      @rawText={{@item.description}}
    />
    <div class="admin-new-feature-details__meta">
      <span class="admin-new-feature-details__date">{{releasedOn @item}}</span>
      {{#if @item.link}}
        <a
          class="admin-new-feature-item__learn-more"
          href={{@item.link}}
          rel="noopener noreferrer"
          target="_blank"
        >{{dIcon "up-right-from-square"}}
          {{i18n "admin.dashboard.new_features.learn_more"}}</a>
      {{/if}}
      {{yield}}
    </div>
  </div>
</template>;

export default DashboardNewFeatureDetails;
