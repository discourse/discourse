import AdminFeatureGrid from "discourse/admin/components/admin-feature-grid";

// Spike: a section page's features.
const AdminFeatureSectionGrid = <template>
  <AdminFeatureGrid @items={{@items}} @sectionId={{@sectionId}} />
</template>;

export default AdminFeatureSectionGrid;
