import AdminDashboardPage from "discourse/admin/components/admin-dashboard-page";

export default <template>
  <AdminDashboardPage
    @endDate={{@controller.end_date}}
    @onChangeQueryParams={{@controller.changeQueryParams}}
    @range={{@controller.range}}
    @startDate={{@controller.start_date}}
  />
</template>
