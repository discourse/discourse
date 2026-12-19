import AdminSiteTexts from "discourse/admin/components/admin-site-texts";

// Spike: Localization › Site texts is today's site texts search, its filters
// in the tab's URL under today's names.
const AdminFeatureSiteTexts = <template>
  <div class="site-texts">
    <AdminSiteTexts
      @embedded={{true}}
      @onChangeQueryParams={{@onChangeQueryParams}}
      @queryParams={{@queryParams}}
    />
  </div>
</template>;

export default AdminFeatureSiteTexts;
