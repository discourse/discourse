import ApiKeysList from "discourse/admin/components/admin-config-areas/api-keys-list";

export default <template>
  <ApiKeysList
    @apiKeys={{@model}}
    @asc={{@controller.isAscending}}
    @loadMore={{@controller.loadMore}}
    @onSort={{@controller.updateSort}}
    @order={{@controller.activeOrder}}
    @username={{@controller.filteredUsername}}
  />
</template>
