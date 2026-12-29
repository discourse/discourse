# frozen_string_literal: true

require "listen"

RSpec.describe Plugin::JsManager do
  describe ".bundle_analysis_assets" do
    let(:directory_name) { "js-manager-spec-plugin" }
    let(:generated) { Rails.root.join("app/assets/generated/#{directory_name}/js/plugins") }

    before do
      described_class.instance_variable_set(:@production_cache, nil)
      allow(Discourse).to receive(:plugins).and_return([stub(directory_name:)])
    end

    after { FileUtils.rm_rf(generated.dirname.dirname) }

    it "is keyed by the directory name of the plugin the report came from" do
      FileUtils.mkdir_p(generated)
      FileUtils.touch(generated.join("#{directory_name}_bundle-analysis-abc123.digested.json"))

      expect(described_class.bundle_analysis_assets).to eq(
        directory_name => "js/plugins/#{directory_name}_bundle-analysis-abc123.digested.json",
      )
    end

    it "leaves out a plugin that has not written one" do
      expect(described_class.bundle_analysis_assets).to eq({})
    end
  end

  describe ".route_bundle_for_path" do
    let(:manifest) do
      {
        "main" => {
          "routeBundles" => [
            { "url" => "chat/visualizer/*", "fileName" => "visualizer.js" },
            { "url" => "chat/*", "fileName" => "chat.js" },
            { "url" => "u/*/preferences/chat/*", "fileName" => "preferences.js" },
          ],
        },
      }
    end

    before { allow(described_class).to receive(:read_manifest).and_return(manifest) }

    def bundle_for(path)
      described_class.route_bundle_for_path("chat", "main", path)
    end

    it "matches an exact url" do
      expect(bundle_for("chat/visualizer")).to eq("js/plugins/visualizer")
    end

    it "prefers the first matching glob, so a specific url wins over a wildcard covering it" do
      # `chat/visualizer` also matches `chat/*`, but is declared first.
      expect(bundle_for("chat/visualizer")).to eq("js/plugins/visualizer")
      expect(bundle_for("chat/c/some-channel/1")).to eq("js/plugins/chat")
    end

    it "matches the bare parent of a trailing wildcard" do
      expect(bundle_for("chat")).to eq("js/plugins/chat")
    end

    it "does not let a wildcard match a sibling with the same prefix" do
      expect(bundle_for("chatter")).to eq(nil)
    end

    it "matches a wildcard standing in for a dynamic segment" do
      expect(bundle_for("u/bob/preferences/chat")).to eq("js/plugins/preferences")
    end

    it "requires the segments after a wildcard to match" do
      expect(bundle_for("u/bob/preferences/account")).to eq(nil)
      expect(bundle_for("u/bob/preferences")).to eq(nil)
    end

    context "with a splat segment" do
      let(:manifest) do
        { "main" => { "routeBundles" => [{ "url" => "c/**/edit/*", "fileName" => "edit.js" }] } }
      end

      it "matches one segment or many, because a splat eats the rest of the route path" do
        expect(bundle_for("c/announcements/edit")).to eq("js/plugins/edit")
        expect(bundle_for("c/parent/child/5/edit")).to eq("js/plugins/edit")
      end

      it "still requires the segments around it to match" do
        expect(bundle_for("c/announcements/5")).to eq(nil)
        expect(bundle_for("c/edit")).to eq(nil)
        expect(bundle_for("x/announcements/5/edit")).to eq(nil)
      end
    end

    it "returns nothing for an unrelated path" do
      expect(bundle_for("latest")).to eq(nil)
    end

    it "returns nothing when the plugin splits no routes" do
      allow(described_class).to receive(:read_manifest).and_return({ "main" => {} })
      expect(bundle_for("chat")).to eq(nil)
    end
  end

  describe "#watch" do
    let(:listen_options) do
      captured = nil
      allow(Listen).to receive(:to) do |*_dirs, options|
        captured = options
        stub(start: nil, stop: nil)
      end

      manager = described_class.new
      allow(manager).to receive(:compile!)
      manager.watch {}

      captured
    end

    # Listen matches these against the path relative to the watched plugin directory.
    def watched?(relative_path)
      !Listen::Silencer.new(**listen_options).silenced?(Pathname.new(relative_path), :file)
    end

    it "ignores files under the plugin's node_modules" do
      expect(watched?("node_modules/discourse/declarations/app/foo.d.ts")).to eq(false)
    end

    it "ignores files under a nested node_modules" do
      expect(watched?("assets/javascripts/node_modules/foo/index.js")).to eq(false)
    end

    it "watches the plugin's own source files" do
      expect(watched?("assets/javascripts/discourse/components/foo.gjs")).to eq(true)
    end
  end

  describe "#compile_js_bundle" do
    let(:directory_name) { "js-manager-compile-spec-plugin" }
    let(:generated_dir) { Rails.root.join("app/assets/generated/#{directory_name}") }

    after { FileUtils.rm_rf(generated_dir) }

    def stub_compiler
      compile_calls = 0
      allow(AssetProcessor).to receive(:digest).and_return("digest")
      allow(AssetProcessor).to receive(:ember_version).and_return("1.0.0")
      allow(Plugin::JsCompiler).to receive(:new) do |_name, **opts|
        compile_calls += 1
        entrypoints = opts[:entrypoints].keys
        result =
          entrypoints.each_with_object({}) do |entrypoint, hash|
            file_name = "#{opts[:filename_prefix]}#{entrypoint}.abc#{opts[:filename_suffix]}.js"
            hash[file_name] = {
              "name" => entrypoint,
              "isEntry" => true,
              "code" => "",
              "imports" => [],
              "modules" => [],
            }
          end
        stub(compile!: result)
      end
      -> { compile_calls }
    end

    it "invalidates the cache when a file moves between entry points" do
      Dir.mktmpdir do |plugin_dir|
        FileUtils.mkdir_p(File.join(plugin_dir, "assets/javascripts"))
        FileUtils.mkdir_p(File.join(plugin_dir, "admin/assets/javascripts"))
        File.write(File.join(plugin_dir, "assets/javascripts/a.js"), "export const a = 1;")
        File.write(File.join(plugin_dir, "assets/javascripts/b.js"), "export const b = 2;")
        File.write(File.join(plugin_dir, "admin/assets/javascripts/c.js"), "export const c = 3;")

        plugin =
          stub(
            name: directory_name,
            directory_name:,
            directory: plugin_dir,
            about_json_metadata: nil,
          )
        calls = stub_compiler

        manager = described_class.new
        manager.compile_js_bundle(plugin)
        expect(calls.call).to eq(1)

        manager.compile_js_bundle(plugin)
        expect(calls.call).to eq(1)

        FileUtils.mv(
          File.join(plugin_dir, "assets/javascripts/b.js"),
          File.join(plugin_dir, "admin/assets/javascripts/b.js"),
        )

        manager.compile_js_bundle(plugin)
        expect(calls.call).to eq(2)
      end
    end

    it "recompiles and rewrites manifest.json when it points to a different digest" do
      Dir.mktmpdir do |plugin_dir|
        FileUtils.mkdir_p(File.join(plugin_dir, "assets/javascripts"))
        File.write(File.join(plugin_dir, "assets/javascripts/a.js"), "export const a = 1;")

        plugin =
          stub(
            name: directory_name,
            directory_name:,
            directory: plugin_dir,
            about_json_metadata: nil,
          )
        calls = stub_compiler

        manager = described_class.new
        manager.compile_js_bundle(plugin)
        expect(calls.call).to eq(1)

        manifest_path = generated_dir.join("manifest.json")
        original_file = JSON.parse(File.read(manifest_path)).dig("main", "fileName")

        stale_file = "#{directory_name}_main.abc-stale123.digested.js"
        stale_path = generated_dir.join("js/plugins", stale_file)
        File.write(stale_path, "")
        File.write(manifest_path, JSON.pretty_generate("main" => { "fileName" => stale_file }))

        manager.compile_js_bundle(plugin)

        expect(calls.call).to eq(2)
        expect(File.exist?(stale_path)).to eq(false)
        expect(JSON.parse(File.read(manifest_path)).dig("main", "fileName")).to eq(original_file)
        expect(File.exist?(generated_dir.join("js/plugins", original_file))).to eq(true)
      end
    end
  end
end
