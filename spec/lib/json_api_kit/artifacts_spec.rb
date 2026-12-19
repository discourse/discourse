# frozen_string_literal: true

RSpec.describe JsonApiKit::Artifacts do
  let(:root) { Pathname(Dir.mktmpdir) }
  let(:formatter) { instance_double(JsonApiKit::WarpDrive::PrettierFormatter) }
  let(:owners) { [described_class::Owner.core] }
  let(:registry) { described_class.registry(owners:) }

  before do
    allow(formatter).to receive(:format) { it }
    allow(JsonApiKit::WarpDrive::PrettierFormatter).to receive(:new).and_return(formatter)
  end

  after { FileUtils.rm_rf(root) }

  describe ".check" do
    subject(:changes) { described_class.check(registry:, root:) }

    it "reports missing core schema files" do
      expect(changes.missing).to include(
        Pathname("frontend/discourse/app/data/schemas/json-api/groups.ts"),
        Pathname("frontend/discourse/app/data/schemas/json-api/index.ts"),
      )
    end

    it "leaves the workspace untouched" do
      expect { changes }.not_to change { root.glob("**/*") }
    end

    context "when the workspace matches generated artifacts" do
      before { described_class.generate(registry:, root:) }

      it { is_expected.to be_empty }
    end
  end

  describe ".generate" do
    subject(:changes) { described_class.generate(registry:, root:) }

    it "writes the groups schema" do
      expect { changes }.to change {
        root.join("frontend/discourse/app/data/schemas/json-api/groups.ts").exist?
      }.to(true)
    end

    it "returns the applied changes" do
      expect(changes.missing).to include(
        Pathname("frontend/discourse/app/data/schemas/json-api/groups.ts"),
      )
    end

    context "when a loaded plugin has no resources while another plugin is unloaded" do
      let(:loaded_owner) do
        described_class::Owner.new(
          name: "loaded-plugin",
          root: Rails.root.join("plugins/loaded-plugin"),
          core: false,
        )
      end
      let(:owners) { [described_class::Owner.core, loaded_owner] }
      let(:loaded_obsolete) do
        root.join("plugins/loaded-plugin/assets/javascripts/discourse/data/schemas/json-api/old.ts")
      end
      let(:unloaded_file) do
        root.join(
          "plugins/unloaded-plugin/assets/javascripts/discourse/data/schemas/json-api/keep.ts",
        )
      end

      before do
        loaded_obsolete.dirname.mkpath
        loaded_obsolete.write("old\n")
        unloaded_file.dirname.mkpath
        unloaded_file.write("keep\n")
      end

      it "removes obsolete files from the loaded plugin" do
        expect { changes }.to change { loaded_obsolete.exist? }.to(false)
      end

      it "preserves files belonging to the unloaded plugin" do
        expect { changes }.not_to change { unloaded_file.read }
      end
    end

    context "when resource discovery raises for an unmanaged directory" do
      let(:unmanaged_owner) do
        described_class::Owner.new(
          name: "unmanaged",
          root: root.join("plugins/unmanaged"),
          core: false,
        )
      end
      let(:owners) { [described_class::Owner.core(root:), unmanaged_owner] }
      let(:existing_file) do
        root.join("plugins/unmanaged/assets/javascripts/discourse/data/schemas/json-api/items.ts")
      end

      before do
        existing_file.dirname.mkpath
        existing_file.write("existing\n")
        unmanaged_owner.resources_dir.mkpath
        unmanaged_owner.resources_dir.join("item_resource.rb").write("# resource\n")
      end

      it "raises DiscoveryError" do
        expect { changes }.to raise_error(described_class::Resources::DiscoveryError, /unmanaged/)
      end

      it "leaves existing artifacts untouched" do
        expect { changes }.to raise_error(
          described_class::Resources::DiscoveryError,
        ).and not_change { existing_file.read }
      end
    end
  end
end
