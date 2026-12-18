import AdminUsersList from "discourse/admin/components/admin-users-list";

export default <template>
  {{#each (array @controller.list) key="@identity" as |list|}}
    <AdminUsersList
      @accountType={{list.accountType}}
      @activation={{list.activation}}
      @asc={{list.asc}}
      @filter={{list.filter}}
      @model={{@model}}
      @onToggleEmails={{@controller.setShowEmails}}
      @order={{list.order}}
      @query={{list.query}}
      @showEmails={{@controller.showEmails}}
    />
  {{/each}}
</template>
