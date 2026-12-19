import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";

export default <template>
  <AdminSearchLogsList
    @loading={{@controller.loading}}
    @logs={{@controller.model}}
    @onChangePeriod={{fn (mut @controller.period)}}
    @onChangeSearchType={{fn (mut @controller.searchType)}}
    @period={{@controller.period}}
    @searchType={{@controller.searchType}}
  />
</template>
