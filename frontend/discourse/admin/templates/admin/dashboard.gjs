import AdminHome from "discourse/admin/components/admin-home";

export default <template>
  <AdminHome
    @onChangeQueryParams={{@controller.changeDashboardQueryParams}}
    @queryParams={{@controller.dashboardQueryParams}}
  />
</template>
