import AdminEmailTemplatesList from "discourse/admin/components/admin-email-templates-list";

export default <template>
  <AdminEmailTemplatesList
    @onToggleOverridden={{@controller.toggleOverridenOnly}}
    @showOverriddenOnly={{@controller.showOverridenOnly}}
    @templates={{@controller.emailTemplates}}
  />
</template>
