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

  describe "#compile!" do
    let(:manager) { described_class.new }

    before do
      allow(manager).to receive(:log)
      allow(manager).to receive(:compile_js_bundle)
      allow(manager).to receive(:production_build?).and_return(false)
      allow(AssetProcessor).to receive(:booted?).and_return(false)
      allow(AssetProcessor).to receive(:timeout=)
    end

    def create_plugin_dir(root, name, files)
      dir = File.join(root, name)
      files.each do |relative_path, content|
        full_path = File.join(dir, relative_path)
        FileUtils.mkdir_p(File.dirname(full_path))
        File.write(full_path, content)
      end
      stub(directory: dir, directory_name: name)
    end

    def with_max_processes_env(value)
      previous = ENV["DISCOURSE_PLUGIN_JS_MAX_PROCESSES"]
      if value.nil?
        ENV.delete("DISCOURSE_PLUGIN_JS_MAX_PROCESSES")
      else
        ENV["DISCOURSE_PLUGIN_JS_MAX_PROCESSES"] = value
      end
      yield
    ensure
      if previous.nil?
        ENV.delete("DISCOURSE_PLUGIN_JS_MAX_PROCESSES")
      else
        ENV["DISCOURSE_PLUGIN_JS_MAX_PROCESSES"] = previous
      end
    end

    it "preloads the processor bundle and compiles plugins largest first with name tiebreaker" do
      Dir.mktmpdir do |tmpdir|
        small_b = create_plugin_dir(tmpdir, "small-b", "assets/javascripts/a.js" => "x" * 60)
        small_a = create_plugin_dir(tmpdir, "small-a", "assets/javascripts/a.js" => "x" * 60)
        medium =
          create_plugin_dir(
            tmpdir,
            "medium",
            "assets/javascripts/nested/a.js" => "x" * 50,
            "admin/assets/javascripts/b.js" => "x" * 50,
          )
        large = create_plugin_dir(tmpdir, "large", "test/javascripts/a.js" => "x" * 300)

        allow(Discourse).to receive(:plugins).and_return([small_b, large, small_a, medium])
        allow(Etc).to receive(:nprocessors).and_return(4)

        events = []
        captured_processes = nil
        allow(AssetProcessor).to receive(:load_or_build_processor_source) { events << :preload }
        allow(Parallel).to receive(:each) do |items, in_processes:, &block|
          events << :parallel
          captured_processes = in_processes
          items.each(&block)
        end

        compiled = []
        allow(manager).to receive(:compile_js_bundle) { |plugin| compiled << plugin }

        with_max_processes_env(nil) { manager.compile! }

        expect(events).to eq(%i[preload parallel])
        expect(captured_processes).to eq(4)
        expect(compiled).to eq([large, medium, small_a, small_b])
      end
    end

    it "excludes test javascripts when ordering production builds" do
      Dir.mktmpdir do |tmpdir|
        mostly_tests =
          create_plugin_dir(
            tmpdir,
            "mostly-tests",
            "assets/javascripts/a.js" => "x" * 10,
            "test/javascripts/a.js" => "x" * 500,
          )
        larger_main =
          create_plugin_dir(tmpdir, "larger-main", "assets/javascripts/a.js" => "x" * 80)

        allow(manager).to receive(:production_build?).and_return(true)
        allow(Discourse).to receive(:plugins).and_return([mostly_tests, larger_main])
        allow(AssetProcessor).to receive(:load_or_build_processor_source)

        compiled = []
        allow(Parallel).to receive(:each) { |items, **_opts, &block| items.each(&block) }
        allow(manager).to receive(:compile_js_bundle) { |plugin| compiled << plugin }

        manager.compile!

        expect(compiled).to eq([larger_main, mostly_tests])
      end
    end

    it "caps parallel processes at 8 by default and respects DISCOURSE_PLUGIN_JS_MAX_PROCESSES" do
      Dir.mktmpdir do |tmpdir|
        plugin = create_plugin_dir(tmpdir, "plugin", "assets/javascripts/a.js" => "x")

        allow(Discourse).to receive(:plugins).and_return([plugin])
        allow(Etc).to receive(:nprocessors).and_return(16)
        allow(AssetProcessor).to receive(:load_or_build_processor_source)

        captured = []
        allow(Parallel).to receive(:each) { |_items, in_processes:| captured << in_processes }

        with_max_processes_env(nil) { manager.compile! }
        with_max_processes_env("3") { manager.compile! }
        with_max_processes_env("0") { manager.compile! }
        with_max_processes_env("3abc") { manager.compile! }
        with_max_processes_env("invalid") { manager.compile! }

        expect(captured).to eq([8, 3, 8, 8, 8])
      end
    end

    it "still preloads and compiles a plugin with an empty JS file" do
      Dir.mktmpdir do |tmpdir|
        empty_js = create_plugin_dir(tmpdir, "empty-js", "assets/javascripts/empty.js" => "")

        allow(Discourse).to receive(:plugins).and_return([empty_js])

        preloaded = false
        allow(AssetProcessor).to receive(:load_or_build_processor_source) { preloaded = true }

        compiled = []
        allow(Parallel).to receive(:each) { |items, **_opts, &block| items.each(&block) }
        allow(manager).to receive(:compile_js_bundle) { |plugin| compiled << plugin }

        manager.compile!

        expect(preloaded).to eq(true)
        expect(compiled).to eq([empty_js])
      end
    end

    it "succeeds without loading the processor bundle when plugins have no JS files" do
      Dir.mktmpdir do |tmpdir|
        ruby_only =
          create_plugin_dir(tmpdir, "ruby-only", "plugin.rb" => "# frozen_string_literal: true\n")

        allow(Discourse).to receive(:plugins).and_return([ruby_only])
        allow(AssetProcessor).to receive(:load_or_build_processor_source).and_raise(
          "processor bundle should not be loaded",
        )

        compiled = []
        allow(Parallel).to receive(:each) { |items, **_opts, &block| items.each(&block) }
        allow(manager).to receive(:compile_js_bundle) { |plugin| compiled << plugin }

        expect { manager.compile! }.not_to raise_error
        expect(compiled).to be_empty
      end
    end
  end
end
