import AdminPermalinkForm from "discourse/admin/components/admin-permalink-form";

export default <template>
  <AdminPermalinkForm
    @onUpdated={{@controller.replacePermalink}}
    @permalink={{@controller.model}}
  />
</template>
