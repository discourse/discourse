import AdminSiteTexts from "discourse/admin/components/admin-site-texts";

export default <template>
  <AdminSiteTexts
    @onChangeQueryParams={{@controller.changeQueryParams}}
    @queryParams={{@controller.siteTextQueryParams}}
  />
</template>
