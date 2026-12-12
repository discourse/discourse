import AdminVideoProviderForm from "discourse/admin/components/admin-video-provider-form";

export default <template>
  <AdminVideoProviderForm
    @adapters={{@controller.model.adapters}}
    @provider={{@controller.model.provider}}
  />
</template>
