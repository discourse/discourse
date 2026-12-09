import ApiKeysList from "discourse/admin/components/admin-config-areas/api-keys-list";

export default <template>
  <ApiKeysList
    @apiKeys={{@model}}
    @filters={{@controller.filters}}
    @loadMore={{@controller.loadMore}}
  />
</template>
