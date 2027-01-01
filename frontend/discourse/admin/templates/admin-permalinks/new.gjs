import AdminPermalinkForm from "discourse/admin/components/admin-permalink-form";

export default <template>
  <AdminPermalinkForm @onCreated={{@controller.addPermalink}} />
</template>
