# frozen_string_literal: true

RSpec.describe JsonApiKit::Artifacts::Resources do
  describe ".discover" do
    subject(:entries) { described_class.discover(owners: [core, plugin_owner]) }

    let(:core) { JsonApiKit::Artifacts::Owner.core }
    let(:plugin) { Discourse.plugins.find { it.directory_name == "discourse-data-explorer" } }
    let(:plugin_owner) { JsonApiKit::Artifacts::Owner.for_plugin(plugin) }
    let(:data_explorer_entries) do
      entries.select { it.resource.name.start_with?("DiscourseDataExplorer::") }
    end

    it "assigns Data Explorer resources exclusively to the plugin owner" do
      expect(data_explorer_entries).to contain_exactly(
        described_class::Entry.new(
          resource: DiscourseDataExplorer::CachedResultResource,
          owner: plugin_owner,
        ),
        described_class::Entry.new(
          resource: DiscourseDataExplorer::QueryResource,
          owner: plugin_owner,
        ),
        described_class::Entry.new(
          resource: DiscourseDataExplorer::QueryRunResource,
          owner: plugin_owner,
        ),
      )
    end
  end
end
