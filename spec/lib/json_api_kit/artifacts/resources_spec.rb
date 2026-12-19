# frozen_string_literal: true

RSpec.describe JsonApiKit::Artifacts::Resources do
  describe ".discover" do
    subject(:entries) { described_class.discover(owners:, autoloader:) }

    let(:autoloader) { Rails.autoloaders.main }
    let(:core) { JsonApiKit::Artifacts::Owner.core }
    let(:owners) { [core] }

    it "discovers core resources" do
      expect(entries.map(&:resource)).to include(GroupResource, UserResource)
    end

    context "when an anonymous resource subclass exists" do
      let!(:anonymous_resource) { Class.new(JsonApiKit::Resource) { type :anonymous_items } }

      it "excludes the anonymous subclass" do
        expect(entries.map(&:resource)).not_to include(anonymous_resource)
      end
    end

    context "when the owner is a plugin" do
      let(:temp_root) { Pathname(Dir.mktmpdir) }
      let(:plugin_owner) do
        JsonApiKit::Artifacts::Owner.new(name: "example-plugin", root: temp_root, core: false)
      end
      let(:owners) { [plugin_owner] }

      after { FileUtils.rm_rf(temp_root) }

      context "when the plugin has no app/resources directory" do
        it { is_expected.to be_empty }
      end

      context "when the plugin has an empty app/resources directory that is not an autoload root" do
        before { temp_root.join("app/resources").mkpath }

        it { is_expected.to be_empty }
      end

      context "when the plugin has Ruby files in an app/resources directory that is not an autoload root" do
        before do
          temp_root.join("app/resources").mkpath
          temp_root.join("app/resources/item_resource.rb").write("# resource\n")
        end

        it "raises DiscoveryError" do
          expect { entries }.to raise_error(
            described_class::DiscoveryError,
            %r{app/resources.*example-plugin.*not an autoload root},
          )
        end
      end

      context "when the plugin directory is a symlink" do
        let(:real_plugin) { temp_root.join("real-plugin") }
        let(:resources_dir) { real_plugin.join("app/resources") }
        let(:symlink_plugin) { temp_root.join("linked-plugin") }
        let(:plugin_owner) do
          JsonApiKit::Artifacts::Owner.new(name: "linked-plugin", root: symlink_plugin, core: false)
        end
        let(:autoloader) { Zeitwerk::Loader.new }

        before do
          resources_dir.mkpath
          resources_dir.join("symlinked_plugin_probe_resource.rb").write(<<~RUBY)
            # frozen_string_literal: true

            class SymlinkedPluginProbeResource < JsonApiKit::Resource
              type :symlinked_plugin_probes
            end
          RUBY
          File.symlink(real_plugin, symlink_plugin)
          autoloader.enable_reloading
          autoloader.push_dir(symlink_plugin.join("app/resources"))
          autoloader.setup
        end

        after do
          autoloader.unload
          autoloader.unregister
        end

        it "discovers the resource under the symlinked plugin" do
          expect(entries).to contain_exactly(
            described_class::Entry.new(resource: SymlinkedPluginProbeResource, owner: plugin_owner),
          )
        end
      end
    end
  end
end
