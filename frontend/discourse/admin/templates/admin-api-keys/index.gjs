import ApiKeysList from "discourse/admin/components/admin-config-areas/api-keys-list";

export default <template>
  <ApiKeysList
    @apiKeys={{@model}}
    @asc={{@controller.isAscending}}
    @filters={{@controller.filters}}
    @loadMore={{@controller.loadMore}}
    @onRevoked={{@controller.refreshList}}
    @onSort={{@controller.updateSort}}
    @order={{@controller.activeOrder}}
  />
</template>
