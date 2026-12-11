import AdminMemberOnboardingItemForm from "discourse/admin/components/admin-member-onboarding-item-form";

export default <template>
  <AdminMemberOnboardingItemForm
    @configuration={{@model.configuration}}
    @item={{@model.item}}
  />
</template>
