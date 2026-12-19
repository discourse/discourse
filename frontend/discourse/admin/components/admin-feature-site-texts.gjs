import AdminSiteTexts from "discourse/admin/components/admin-site-texts";

// Today's site texts search (/admin/customize/site_texts) in the Site texts
// tab of Localization, its filters in the tab's URL under today's names.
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
