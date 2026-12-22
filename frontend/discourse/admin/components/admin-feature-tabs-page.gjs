import AdminFeatureCard from "discourse/admin/components/admin-feature-card";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import AdminFeaturePageStats from "discourse/admin/components/admin-feature-page-stats";
import { featureTabParts } from "discourse/admin/lib/admin-ia-registry";

// A feature's page of cards, one per tab: where its breadcrumb leads.
const AdminFeatureTabsPage = <template>
  <div class="admin-feature-item" data-feature-id={{@item.id}}>
    <AdminFeatureItemHeader
      @breadcrumbs={{@breadcrumbs}}
      @hideTabs={{true}}
      @item={{@item}}
    />

    <div class="admin-feature-list --section">
      {{#if @item.stats}}
        <AdminFeaturePageStats @page={{@item.id}} />
      {{/if}}
      {{#each (featureTabParts @item) as |part|}}
        <section
          class="admin-feature-list__section"
          data-feature-group={{part.id}}
        >
          {{#if part.title}}
            <h2 class="admin-feature-list__section-title">{{part.title}}</h2>
          {{/if}}
          <div class="admin-feature-grid">
            {{#each part.tabs as |tab|}}
              <AdminFeatureCard @item={{@item}} @tab={{tab}} />
            {{/each}}
          </div>
        </section>
      {{/each}}
    </div>
  </div>
</template>;

export default AdminFeatureTabsPage;
