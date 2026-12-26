import AdminDashboardPage from "discourse/admin/components/admin-dashboard-page";
import AdminHome from "discourse/admin/components/admin-home";

export default <template>
  {{#if @controller.showsHome}}
    <AdminHome />
  {{else}}
    <AdminDashboardPage
      @endDate={{@controller.end_date}}
      @onChangeQueryParams={{@controller.changeQueryParams}}
      @range={{@controller.range}}
      @startDate={{@controller.start_date}}
    />
  {{/if}}
</template>
