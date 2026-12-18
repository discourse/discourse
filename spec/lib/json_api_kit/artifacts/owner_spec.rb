# frozen_string_literal: true

RSpec::Matchers.alias_matcher :reference_owner, :be_can_reference

RSpec.describe JsonApiKit::Artifacts::Owner do
  describe ".core" do
    subject(:owner) { described_class.core(root: "/repo") }

    it { is_expected.to be_core }

    it "normalizes the root to a Pathname" do
      expect(owner.root).to eq(Pathname("/repo"))
    end
  end

  describe ".for_plugin" do
    subject(:owner) { described_class.for_plugin(plugin) }

    let(:plugin) do
      instance_double(
        Plugin::Instance,
        directory_name: "discourse-data-explorer",
        directory: "/repo/plugins/discourse-data-explorer",
      )
    end

    it { is_expected.not_to be_core }

    it "uses the plugin directory name" do
      expect(owner.name).to eq("discourse-data-explorer")
    end

    it "uses the plugin directory as root" do
      expect(owner.root).to eq(Pathname("/repo/plugins/discourse-data-explorer"))
    end
  end

  describe ".all" do
    subject(:owners) { described_class.all(root: "/repo", plugins:) }

    let(:beta_plugin) do
      instance_double(
        Plugin::Instance,
        directory_name: "beta-plugin",
        directory: "/repo/plugins/beta-plugin",
      )
    end
    let(:alpha_plugin) do
      instance_double(
        Plugin::Instance,
        directory_name: "alpha-plugin",
        directory: "/repo/plugins/alpha-plugin",
      )
    end
    let(:plugins) { [beta_plugin, alpha_plugin] }

    it "lists core before plugins in directory order" do
      expect(owners.map(&:name)).to eq(%w[core alpha-plugin beta-plugin])
    end
  end

  describe "#resources_dir" do
    subject(:resources_dir) { owner.resources_dir }

    let(:owner) { described_class.core(root: "/repo") }

    it "returns app/resources under root" do
      expect(resources_dir).to eq(Pathname("/repo/app/resources"))
    end
  end

  describe "#can_reference?" do
    let(:core) { described_class.core(root: "/repo") }
    let(:plugin_a) do
      described_class.new(name: "plugin-a", root: "/repo/plugins/plugin-a", core: false)
    end
    let(:plugin_b) do
      described_class.new(name: "plugin-b", root: "/repo/plugins/plugin-b", core: false)
    end

    context "when the owner is core" do
      subject(:owner) { core }

      it { is_expected.to reference_owner(core) }
      it { is_expected.not_to reference_owner(plugin_a) }
    end

    context "when the owner is a plugin" do
      subject(:owner) { plugin_a }

      it { is_expected.to reference_owner(core) }
      it { is_expected.to reference_owner(plugin_a) }
      it { is_expected.not_to reference_owner(plugin_b) }
    end
  end
end
