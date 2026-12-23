# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require_relative "../../script/test_impact/map"
require_relative "../../script/test_impact/plugin_dependencies"

RSpec.describe TestImpact::Map do
  describe "#check_environment!" do
    let(:image) { "sha256:#{"a" * 64}" }
    let(:recording) { described_class.build([], branch: "release/2026.11", image:) }

    it "accepts a matching branch and pinned image after a map round trip" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "map.gz")
        recording.dump(path)
        map = described_class.load(path)
        expect { map.check_environment!(branch: "release/2026.11", image:) }.not_to raise_error
      end
    end

    it "rejects recordings from other branches" do
      expect { recording.check_environment!(branch: "main", image:) }.to raise_error(
        RuntimeError,
        /branch/,
      )
    end

    it "rejects missing, mutable or changed image identifiers" do
      [nil, "release", "sha256:#{"b" * 64}"].each do |digest|
        expect {
          recording.check_environment!(branch: "release/2026.11", image: digest)
        }.to raise_error(RuntimeError, /digest/)
      end
    end

    it "rejects legacy maps even when the runner also lacks metadata" do
      expect {
        described_class.build([]).check_environment!(branch: nil, image: nil)
      }.to raise_error(RuntimeError, /branch/)
    end
  end

  describe "#runnable_files" do
    it "keeps unseen specs and rechecks a previously empty file when it changes" do
      Dir.mktmpdir do |root|
        empty = File.join(root, "empty_spec.rb")
        File.write(empty, "")
        recording = File.join(root, "recording.gz")
        Zlib::GzipWriter.open(recording) do |gz|
          gz.puts(
            JSON.generate(
              methods: {
              },
              empty_specs: {
                "empty_spec.rb" => Digest::SHA256.file(empty).hexdigest,
              },
            ),
          )
        end
        path = File.join(root, "map.gz")
        described_class.build([recording]).dump(path)
        map = described_class.load(path)
        files = %w[empty_spec.rb unseen_spec.rb]

        expect(map.runnable_files(files, root:)).to eq(["unseen_spec.rb"])
        File.write(empty, 'RSpec.describe("Example") { it("runs") {} }')
        expect(map.runnable_files(files, root:)).to eq(files)
      end
    end

    it "trusts a real example over an empty observation from another worker" do
      Dir.mktmpdir do |root|
        file = "active_spec.rb"
        File.write(File.join(root, file), "")
        recording = File.join(root, "recording.gz")
        Zlib::GzipWriter.open(recording) do |gz|
          gz.puts(JSON.generate(spec: file, files: {}))
          gz.puts(JSON.generate(methods: {}, empty_specs: { file => Digest::SHA256.hexdigest("") }))
        end
        map = described_class.build([recording])
        expect(map.runnable_files([file], root:)).to eq([file])
      end
    end

    it "keeps the full inventory for a map without registration data" do
      files = %w[spec/new_spec.rb plugins/new/test/unit/new-test.js]
      expect(described_class.new("specs" => []).runnable_files(files)).to eq(files)
    end
  end

  let(:site_settings) { <<~YAML }
    posting:
      max_post_length:
        client: true
        default: 32000
      min_post_length:
        default: 20
  YAML

  let(:server_locale) { <<~YAML }
    en:
      post:
        edit: "Edit"
        delete: "Delete"
      topic:
        title: "Title"
  YAML

  let(:gemfile_lock) { <<~LOCK }
    GEM
      remote: https://rubygems.org/
      specs:
        crass (1.0.7)
        rack (3.0.0)
        rubocop (1.80.0)
        sanitize (7.0.0)
          crass (~> 1.0.2)
        oj (3.16.0)

    PLATFORMS
      ruby

    DEPENDENCIES
      sanitize

    RUBY VERSION
       ruby 4.0.0p0

    BUNDLED WITH
       2.7.0
  LOCK

  # app/models/thing.rb: methods at 5-7 (`double`) and 9-11 (`unused`), a
  # class-level block at line 3, a constant at line 2.
  def build_map(dir)
    path = File.join(dir, "recording-0-1.jsonl.gz")
    Zlib::GzipWriter.open(path) do |gz|
      gz.puts(
        {
          spec: "spec/double_spec.rb",
          seconds: 2.5,
          files: {
            "app/models/thing.rb" => [[5, 7]],
            "frontend/discourse/app/thing.js" => [[1, 20], [5, 8]],
          },
          settings: ["max_post_length"],
          keys: ["post"],
          locales: ["en"],
          tables: ["posts"],
          gems: %w[crass sanitize],
        }.to_json,
      )
      gz.puts(
        {
          spec: "spec/block_spec.rb",
          seconds: 1.5,
          files: {
            "app/models/thing.rb" => [[3, 3]],
            "frontend/discourse/app/thing.js" => [[1, 20], [10, 12]],
          },
          settings: ["min_post_length"],
          keys: %w[post.edit topic.title],
          locales: %w[en fr],
          tables: %w[topics chat_messages],
          reads: ["spec/fixtures/logo.png"],
        }.to_json,
      )
      gz.puts(
        {
          spec: "spec/integrity_spec.rb",
          files: {
          },
          reads: %w[config/site_settings.yml Gemfile.lock],
        }.to_json,
      )
      gz.puts(
        {
          methods: {
            "app/models/thing.rb" => [[5, 7], [9, 11]],
            "frontend/discourse/app/thing.js" => [[1, 20], [5, 8], [10, 12]],
            "lib/plugin/setup.rb" => [[2, 4]],
          },
          boot: {
            "lib/plugin/setup.rb" => [[2, 4]],
          },
          gems: {
            loaded: %w[crass oj rack sanitize],
            boot: ["rack"],
            native: ["oj"],
          },
        }.to_json,
      )
    end
    described_class.build([path])
  end

  def select(diff, translate: ->(_path, hunks) { hunks })
    sources = {
      "config/site_settings.yml" => site_settings,
      "config/locales/server.en.yml" => server_locale,
      "config/locales/server.fr.yml" => server_locale.sub("en:", "fr:"),
      "config/locales/server.de.yml" => server_locale.sub("en:", "de:"),
      "Gemfile.lock" => gemfile_lock,
    }
    Dir.mktmpdir("test-impact") do |dir|
      build_map(dir).select(TestImpact::Diff.parse(diff), source: sources.method(:[]), translate:)
    end
  end

  def diff(path, hunk_header)
    <<~DIFF
      diff --git a/#{path} b/#{path}
      --- a/#{path}
      +++ b/#{path}
      #{hunk_header}
    DIFF
  end

  describe "opt-in CSS selection" do
    let(:path) { "app/assets/stylesheets/common/base/list.scss" }
    let(:source) { ".list {\n  display: flex;\n  gap: 1em;\n  color: red;\n}\n" }
    let(:tests) do
      %w[
        spec/system/list_spec.rb
        plugins/one/test/list-test.gjs
        spec/system/unmeasured_spec.rb
        spec/system/other_spec.rb
        spec/reader_spec.rb
      ]
    end
    let(:map) do
      described_class.new(
        "specs" => tests,
        "files" => {
        },
        "reads" => {
          path => [4],
        },
        "css" => {
          path => {
            "1" => [0],
            "3" => [1],
            "10" => [3],
          },
        },
      )
    end
    let(:patch) { "@@ -3 +3 @@\n-  gap: 1em;\n+  gap: 2em;" }

    def selected(hunks, text = source)
      changes = TestImpact::Diff.parse(diff(path, hunks))
      map.select(changes, css_source: ->(_) { text }).specs
    end

    it "unions rule and declaration callers with unmeasured tests and file readers" do
      expect(selected(patch)).to match_array(tests - ["spec/system/other_spec.rb"])
    end

    it "keeps broad coverage without opt-in or a verified base stylesheet" do
      expect(map.select(TestImpact::Diff.parse(diff(path, patch))).specs).to match_array(tests)
      expect(selected(patch, nil)).to match_array(tests)
    end

    it "falls back for edits to selectors, property names, variables and global rules" do
      expect(selected("@@ -1 +1 @@\n-.list {\n+.items {")).to match_array(tests)
      expect(selected(patch.sub("+  gap:", "+  margin:"))).to match_array(tests)
      expect(selected(patch.sub("2em", "$space"))).to match_array(tests)
      expect(selected(patch, source.sub(".list", ":root"))).to match_array(tests)
      expect(
        selected(patch, source.sub(".list", "*,\n.list").sub("  display: flex;\n", "")),
      ).to match_array(tests)
    end

    it "falls back for insertions, deletions and partially observed hunks" do
      expect(selected("@@ -2,0 +3 @@\n+  gap: 1em;")).to match_array(tests)
      expect(selected("@@ -3 +2,0 @@\n-  gap: 1em;")).to match_array(tests)
      expect(selected(patch + "\n@@ -4 +4 @@\n-  color: red;\n+  color: blue;")).to match_array(
        tests,
      )
    end
  end

  describe "cached plugin registries" do
    let(:recording) do
      Dir.mktmpdir do |dir|
        registry = "plugins/one/lib/registry.rb"
        FileUtils.mkdir_p(File.join(dir, File.dirname(registry)))
        FileUtils.mkdir_p(File.join(dir, "plugins/provider"))
        File.write(File.join(dir, "plugins/provider/plugin.rb"), "module Provider\nend")
        File.write(
          File.join(dir, "plugins/one/plugin.rb"),
          "module One\nend\nProvider::Tools.register",
        )
        File.write(File.join(dir, registry), <<~RUBY)
          # test-impact: registry lookup
          def entries
            @entries ||= discover
          end

          def other
          end
        RUBY
        path = File.join(dir, "tests.gz")
        Zlib::GzipWriter.open(path) do |gz|
          gz.puts(JSON.generate(TestImpact::PluginDependencies.scan(dir)))
          gz.puts(
            JSON.generate(spec: "plugins/two/spec/warm_spec.rb", files: { registry => [[2, 4]] }),
          )
          gz.puts(JSON.generate(spec: "spec/other_spec.rb", files: { registry => [[6, 7]] }))
          gz.puts(
            JSON.generate(
              spec: "spec/cold_spec.rb",
              files: {
                "plugins/one/lib/build.rb" => [[1, 3]],
              },
            ),
          )
        end
        described_class.build([path])
      end
    end

    it "adds warm callers alongside direct coverage only when enabled" do
      changes = TestImpact::Diff.parse(diff("plugins/one/lib/build.rb", "@@ -2 +2 @@"))
      expect(recording.select(changes).specs).to contain_exactly("spec/cold_spec.rb")
      expect(recording.select(changes, include_registry_lookups: true).specs).to contain_exactly(
        "spec/cold_spec.rb",
        "plugins/two/spec/warm_spec.rb",
      )
    end

    it "includes warm callers when an upstream provider changes" do
      changes = [TestImpact::Diff::Change.new(new_path: "plugins/provider/lib/tool.rb")]
      expect(recording.select(changes).specs).not_to include("plugins/two/spec/warm_spec.rb")
      expect(recording.select(changes, include_registry_lookups: true).specs).to include(
        "plugins/two/spec/warm_spec.rb",
      )
    end

    it "ignores browser, test and unrelated plugin changes" do
      changes =
        %w[
          plugins/one/assets/panel.js
          plugins/one/assets/item.scss
          plugins/one/spec/item_spec.rb
          plugins/two/lib/build.rb
        ].map { |path| TestImpact::Diff::Change.new(new_path: path) }
      expect(recording.select(changes, include_registry_lookups: true).specs).not_to include(
        "plugins/two/spec/warm_spec.rb",
      )
    end
  end

  describe "browser and plugin dependencies" do
    let(:map) do
      Dir.mktmpdir("test-impact") do |dir|
        sources = {
          "one/plugin.rb" => "module ::One\nend\nenabled_site_setting :one_enabled",
          "two/plugin.rb" => "module ::Two\nend",
          "two/assets/component.gjs" => 'import Item from "discourse/plugins/one/lib/item"',
          "three/plugin.rb" => "Two::Item",
          "three/assets/item.js" => 'import "discourse/plugins/two/lib/item"',
          "one/assets/item.js" => 'import "discourse/plugins/three/lib/item"',
          "four/test/integration-test.js" => "siteSettings.one_enabled",
          "one/lib/loop.rb" => 'requires_plugin "three"',
          "four/plugin.rb" => "SiteSetting.one_enabled",
          "four/assets/panel.js" => "this.siteSettings.one_enabled",
          "other/plugin.rb" => "module ::Other\nend",
          "other/assets/view.js" => 'import "discourse/plugins/four/panel"',
        }
        sources.each do |name, source|
          path = File.join(dir, "plugins", name)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, source)
        end

        recording = File.join(dir, "tests.gz")
        Zlib::GzipWriter.open(recording) do |gz|
          gz.puts(JSON.generate(TestImpact::PluginDependencies.scan(dir)))
          gz.puts(
            JSON.generate(
              spec: "plugins/four/test/integration-test.js",
              files: {
                "plugins/four/assets/panel.js" => [[1, 1]],
              },
            ),
          )
          gz.puts(
            JSON.generate(
              spec: "spec/system/integration_spec.rb",
              css: {
                "app/assets/stylesheets/common.scss" => [2, 3],
              },
              files: {
                "plugins/two/assets/component.gjs" => [[1, 2]],
              },
            ),
          )
          gz.puts(
            JSON.generate(
              spec: "spec/system/unrelated_spec.rb",
              files: {
                "plugins/two/assets/unrelated.gjs" => [[1, 2]],
              },
            ),
          )
          %w[one two three four other].each do |name|
            gz.puts(JSON.generate(spec: "plugins/#{name}/test/item-test.gjs", files: {}))
            gz.puts(JSON.generate(spec: "plugins/#{name}/spec/item_spec.rb", files: {}))
          end
          gz.puts(
            JSON.generate(
              spec: "spec/system/page_spec.rb",
              files: {
                "plugins/one/lib/item.rb" => [[2, 4]],
              },
            ),
          )
          gz.puts(
            JSON.generate(
              spec: "spec/assets_spec.rb",
              files: {
              },
              reads: ["plugins/one/assets/item.scss"],
            ),
          )
        end
        path = File.join(dir, "map.gz")
        described_class.build([recording]).dump(path)
        described_class.load(path)
      end
    end

    def changed(path)
      map.select(TestImpact::Diff.parse(diff(path, "@@ -2 +2 @@")))
    end

    it "runs core, plugin and theme system specs on browser driver changes" do
      driver = "spec/support/system/driver.rb"
      files = %w[
        spec/system/page_spec.rb
        plugins/a/spec/system/chat_spec.rb
        tmp/themes/b/spec/system/button_spec.rb
      ]
      recording =
        described_class.new(
          "specs" =>
            files + %w[spec/models/model_spec.rb frontend/discourse/tests/unit/page-test.js],
          "files" => {
            driver => {
              "ranges" => [[1, 5, [0]]],
              "methods" => [[1, 5]],
            },
          },
        )
      change = TestImpact::Diff::Change.new(old_path: driver, new_path: driver, hunks: [[2, 2]])
      selection = recording.select([change])
      expect(selection.unmapped).to be_empty
      expect(selection.specs).to match_array(files)
    end

    it "keeps cache readers in shadow when the manager spec is missing" do
      style = "app/assets/stylesheets/common.scss"
      recording =
        described_class.new(
          "specs" => %w[spec/system/page_spec.rb spec/request_spec.rb],
          "files" => {
          },
          "stylesheet_hash_reads" => {
            style => [1],
          },
        )
      change = TestImpact::Diff::Change.new(old_path: style, new_path: style)
      expect(recording.select([change], scope_stylesheets: true).specs).to match_array(
        recording.specs,
      )
    end

    it "keeps measured rule use separate from conservative stylesheet selection" do
      path = "app/assets/stylesheets/common.scss"
      expect(map.css_callers(path, 2)).to eq(["spec/system/integration_spec.rb"])
      expect(map.css_callers(path, 4)).to be_empty
      expect(changed(path).specs).to include("spec/system/unrelated_spec.rb")
    end

    it "follows browser imports through cycles and keeps direct tests and stylesheet readers" do
      selection = changed("plugins/one/assets/item.scss")

      expect(selection.unmapped).to be_empty
      expect(selection.specs).to contain_exactly(
        "plugins/one/test/item-test.gjs",
        "plugins/two/test/item-test.gjs",
        "plugins/three/test/item-test.gjs",
        "plugins/four/test/integration-test.js",
        "spec/system/integration_spec.rb",
        "spec/system/page_spec.rb",
        "spec/assets_spec.rb",
      )
    end

    it "scopes missing JavaScript coverage to browser tests including foreign callers" do
      selection = changed("plugins/one/assets/javascripts/item.gts")

      expect(selection.unmapped).to be_empty
      expect(selection.specs).to contain_exactly(
        "plugins/one/test/item-test.gjs",
        "plugins/two/test/item-test.gjs",
        "plugins/three/test/item-test.gjs",
        "plugins/four/test/integration-test.js",
        "spec/system/integration_spec.rb",
        "spec/system/page_spec.rb",
      )
    end

    it "keeps the broad fallback when combining older plugin recordings" do
      Dir.mktmpdir("test-impact") do |dir|
        path = File.join(dir, "recording.gz")
        Zlib::GzipWriter.open(path) do |gz|
          gz.puts(JSON.generate(plugin_consumers: { "one" => ["two"] }))
          gz.puts(JSON.generate(plugin_consumers: {}, browser_references: {}))
          gz.puts(JSON.generate(spec: "plugins/one/test/a-test.js", files: {}))
          gz.puts(JSON.generate(spec: "plugins/two/test/b-test.js", files: {}))
        end
        legacy = described_class.build([path])
        changes = TestImpact::Diff.parse(diff("plugins/one/assets/item.css", "@@ -1 +1 @@"))

        expect(legacy.select(changes).specs).to eq(legacy.specs)
      end
    end

    it "falls back to browser tests for a module without executed ranges" do
      expect(changed("frontend/discourse/app/lib/new.ts").specs).to eq(
        map.specs.grep(/-test|system/).sort,
      )
    end

    it "selects every recorded browser test for shared styles" do
      expect(changed("app/assets/stylesheets/common.scss").specs).to eq(
        map.specs.grep(/-test|system/).sort,
      )
    end

    it "keeps owned tests and the foreign specs that reach each integration through a cycle" do
      Dir.mktmpdir("test-impact") do |dir|
        %w[one two three].each { |name| FileUtils.mkdir_p("#{dir}/plugins/#{name}") }
        File.write("#{dir}/plugins/one/plugin.rb", "module One\nend")
        File.write(
          "#{dir}/plugins/two/plugin.rb",
          "module Two\nend\nOne::Client.call\nThree::Client.call",
        )
        File.write("#{dir}/plugins/three/plugin.rb", "module Three\nend\nTwo::Client.call")
        entry = "plugins/two/plugin.rb"
        recording = File.join(dir, "worker.gz")
        Zlib::GzipWriter.open(recording) do |gz|
          gz.puts(JSON.generate(TestImpact::PluginDependencies.scan(dir)))
          gz.puts(
            JSON.generate(
              spec: "plugins/one/spec/source_spec.rb",
              files: {
                "plugins/one/plugin.rb" => [[1, 1]],
              },
            ),
          )
          gz.puts(JSON.generate(spec: "plugins/two/spec/owned_spec.rb", files: {}))
          gz.puts(JSON.generate(spec: "plugins/three/spec/owned_spec.rb", files: {}))
          gz.puts(JSON.generate(spec: "spec/reader_spec.rb", files: {}, reads: [entry]))
          [1, 3, 4].each do |line|
            gz.puts(
              JSON.generate(spec: "spec/line_#{line}_spec.rb", files: { entry => [[line, line]] }),
            )
          end
        end

        map = described_class.build([recording])
        changes = TestImpact::Diff.parse(diff("plugins/one/plugin.rb", "@@ -1 +1 @@"))
        result = map.select(changes)
        expect(result.unmapped).to be_empty
        expect(result.specs).to contain_exactly(
          "plugins/one/spec/source_spec.rb",
          "plugins/two/spec/owned_spec.rb",
          "plugins/three/spec/owned_spec.rb",
          "spec/reader_spec.rb",
          "spec/line_3_spec.rb",
          "spec/line_4_spec.rb",
        )
      end
    end

    it "keeps foreign backend callers when reference locations are unavailable" do
      legacy =
        described_class.new(
          "specs" => %w[plugins/two/spec/owned_spec.rb spec/foreign_spec.rb],
          "plugin_consumers" => {
            "one" => ["two"],
          },
          "files" => {
            "plugins/one/plugin.rb" => {
              "methods" => [],
              "ranges" => [[1, 1, [0]]],
            },
            "plugins/two/plugin.rb" => {
              "ranges" => [[1, 2, [1]]],
            },
          },
        )
      changes = TestImpact::Diff.parse(diff("plugins/one/plugin.rb", "@@ -1 +1 @@"))

      result = legacy.select(changes)
      expect(result.unmapped).to be_empty
      expect(result.specs).to contain_exactly(
        "plugins/two/spec/owned_spec.rb",
        "spec/foreign_spec.rb",
      )
    end

    it "keeps broad QUnit coverage for plugin registration changes even after a scoped edit" do
      patch =
        diff("plugins/one/lib/item.rb", "@@ -2 +2 @@") +
          diff("plugins/one/plugin.rb", "@@ -1 +1 @@")
      expect(map.select(TestImpact::Diff.parse(patch)).specs).to include(
        "plugins/four/test/item-test.gjs",
        "plugins/other/test/item-test.gjs",
      )
    end

    it "keeps direct consumers, integration callers and readers in the system shadow prediction" do
      source = "plugins/one/lib/item.rb"
      integration = "plugins/three/lib/integration.rb"
      asset = "plugins/three/assets/panel.js"
      explicit = "plugins/three/spec/system/integration_spec.rb"
      compatibility = "plugins/four/spec/system/compatibility_spec.rb"
      specs =
        %w[
          plugins/two/spec/system/direct_spec.rb
          plugins/three/spec/system/unrelated_spec.rb
          spec/system/caller_spec.rb
          spec/system/reader_spec.rb
          spec/system/page_spec.rb
          plugins/three/spec/backend_spec.rb
          plugins/four/spec/system/unrelated_spec.rb
        ] + [explicit, compatibility]
      recording =
        described_class.new(
          "specs" => specs,
          "plugin_consumers" => {
            "one" => %w[two four],
            "two" => ["three"],
          },
          "backend_references" => {
            "one" => [["plugins/two/plugin.rb", 1], [compatibility, 2]],
            "two" => [[integration, 4], [asset, 0], [explicit, 1]],
          },
          "browser_references" => {
          },
          "reads" => {
            asset => [3],
          },
          "files" => {
            source => {
              "methods" => [],
              "ranges" => [[1, 1, []]],
            },
            integration => {
              "ranges" => [[3, 5, [2]]],
            },
            asset => {
              "ranges" => [[1, 3, [4]]],
            },
          },
        )
      changes = TestImpact::Diff.parse(diff(source, "@@ -1 +1 @@"))

      expect(recording.select(changes).specs).to match_array(specs)
      expect(recording.select(changes, scope_system: true).specs).to contain_exactly(
        "plugins/two/spec/system/direct_spec.rb",
        "spec/system/caller_spec.rb",
        "spec/system/reader_spec.rb",
        "plugins/three/spec/backend_spec.rb",
        explicit,
        compatibility,
      )
    end

    describe "direct plugin system predictions" do
      let(:integration) { "plugins/two/lib/integration.rb" }
      let(:explicit) { "plugins/two/spec/system/compatibility_spec.rb" }
      let(:specs) do
        %w[
          plugins/two/spec/system/other_method_spec.rb
          plugins/two/spec/system/reader_spec.rb
          plugins/two/spec/system/unrelated_spec.rb
          plugins/two/spec/backend_spec.rb
        ] + [explicit]
      end
      let(:changes) { [TestImpact::Diff::Change.new(new_path: "plugins/one/lib/item.rb")] }
      let(:data) do
        {
          "specs" => specs,
          "plugin_consumers" => {
            "one" => ["two"],
          },
          "backend_references" => {
            "one" => [[integration, 4], [explicit, 2]],
          },
          "browser_references" => {
          },
          "reads" => {
            integration => [1],
          },
          "files" => {
            integration => {
              "ranges" => [[7, 9, [0]]],
            },
          },
        }
      end

      it "keeps callers of other methods, readers and explicit specs in shadow mode" do
        recording = described_class.new(data)
        expect(recording.select(changes).specs).to match_array(specs)
        expect(
          recording.select(changes, scope_system: true, scope_backend: true).specs,
        ).to match_array(specs - ["plugins/two/spec/system/unrelated_spec.rb"])
      end

      it "keeps all owned specs if a second integration file has no coverage" do
        data["backend_references"]["one"] << ["plugins/two/lib/other.rb", 2]
        expect(described_class.new(data).select(changes, scope_system: true).specs).to match_array(
          specs,
        )
      end

      it "keeps all owned specs if only backend tests exercised the integration" do
        data["reads"].clear
        data["files"][integration]["ranges"] = [[3, 5, [3]]]
        expect(described_class.new(data).select(changes, scope_system: true).specs).to match_array(
          specs,
        )
      end
    end

    it "requires provider execution for indirect Ruby callers only in measured shadow predictions" do
      provider = "plugins/two/lib/provider.rb"
      integration = "plugins/three/lib/integration.rb"
      specs = %w[
        plugins/two/spec/system/direct_spec.rb
        plugins/three/spec/system/caller_spec.rb
        plugins/three/spec/system/constant_check_spec.rb
        plugins/three/spec/system/reader_spec.rb
        spec/requests/backend_spec.rb
      ]
      data = {
        "specs" => specs,
        "plugin_consumers" => {
          "one" => ["two"],
          "two" => ["three"],
        },
        "backend_references" => {
          "one" => [["plugins/two/plugin.rb", 1]],
          "two" => [[integration, 4]],
        },
        "browser_references" => {
        },
        "missed_references" => {
        },
        "reads" => {
          integration => [3],
        },
        "files" => {
          provider => {
            "ranges" => [[1, 2, [1]]],
          },
          integration => {
            "ranges" => [[3, 5, [1, 2, 3, 4]]],
          },
        },
      }
      changes = [TestImpact::Diff::Change.new(new_path: "plugins/one/lib/item.rb")]
      recording = described_class.new(data)

      expect(recording.select(changes).specs).to match_array(specs)
      expect(recording.select(changes, scope_system: true).specs).to match_array(
        specs - ["plugins/three/spec/system/constant_check_spec.rb"],
      )
      legacy = described_class.new(data.except("missed_references"))
      expect(legacy.select(changes, scope_system: true).specs).to match_array(specs)

      data["files"][provider]["ranges"] = [[1, 2, [4]]]
      unmeasured = described_class.new(data)
      expect(unmeasured.select(changes, scope_system: true).specs).to match_array(specs)
    end

    it "keeps backend integrations without selecting every indirect or spec-only consumer in shadow mode" do
      integration = "plugins/three/lib/integration.rb"
      explicit = "plugins/four/spec/compatibility_spec.rb"
      specs =
        %w[
          plugins/two/spec/direct_spec.rb
          plugins/three/spec/caller_spec.rb
          plugins/three/spec/reader_spec.rb
          plugins/three/spec/unrelated_spec.rb
          plugins/four/spec/unrelated_spec.rb
          plugins/five/spec/legacy_spec.rb
        ] + [explicit]
      recording =
        described_class.new(
          "specs" => specs,
          "plugin_consumers" => {
            "one" => %w[two four],
            "two" => %w[three five],
            "three" => ["two"],
          },
          "backend_references" => {
            "one" => [["plugins/two/plugin.rb", 1], [explicit, 2]],
            "two" => [[integration, 4]],
            "three" => [["plugins/two/plugin.rb", 2]],
          },
          "browser_references" => {
          },
          "reads" => {
            integration => [2],
          },
          "files" => {
            integration => {
              "ranges" => [[3, 5, [1]], [7, 9, [3]]],
            },
          },
        )
      changes = [TestImpact::Diff::Change.new(new_path: "plugins/one/lib/item.rb")]

      expect(recording.select(changes).specs).to match_array(specs)
      expect(
        recording.select(changes, scope_system: true, scope_backend: true).specs,
      ).to contain_exactly(
        "plugins/two/spec/direct_spec.rb",
        "plugins/three/spec/caller_spec.rb",
        "plugins/three/spec/reader_spec.rb",
        "plugins/five/spec/legacy_spec.rb",
        explicit,
      )
    end

    it "keeps browser imports but drops unrelated page loads only for scoped shadow edits" do
      patch = diff("plugins/one/lib/item.rb", "@@ -2 +2 @@")
      selection = map.select(TestImpact::Diff.parse(patch), scope_system: true)
      expect(selection.specs).to include("spec/system/integration_spec.rb")
      expect(selection.specs).not_to include("spec/system/unrelated_spec.rb")

      patch += diff("plugins/one/plugin.rb", "@@ -1 +1 @@")
      expect(map.select(TestImpact::Diff.parse(patch), scope_system: true).specs).to include(
        "spec/system/unrelated_spec.rb",
      )
    end

    it "keeps backend and system consumers but scopes QUnit to browser integrations" do
      expect(changed("plugins/one/lib/item.rb").specs).to contain_exactly(
        "spec/system/page_spec.rb",
        "plugins/two/spec/item_spec.rb",
        "plugins/two/test/item-test.gjs",
        "plugins/three/spec/item_spec.rb",
        "plugins/three/test/item-test.gjs",
        "plugins/other/spec/item_spec.rb",
        "plugins/four/spec/item_spec.rb",
        "plugins/four/test/integration-test.js",
        "spec/system/integration_spec.rb",
        "spec/system/unrelated_spec.rb",
      )
    end
  end

  describe "#select" do
    it "selects the specs that ran the method a hunk touches" do
      selection = select(diff("app/models/thing.rb", "@@ -6 +6 @@"))

      expect(selection.specs).to eq(["spec/double_spec.rb"])
    end

    it "selects the specs that ran a class-level block a hunk touches" do
      selection = select(diff("app/models/thing.rb", "@@ -3 +3 @@"))

      expect(selection.specs).to eq(["spec/block_spec.rb"])
    end

    it "reads hunks in the map's line numbers through the translator" do
      # Two lines added above since the map: the base's line 4 is the map's 6.
      shifted = ->(_path, hunks) { hunks.map { |first, last| [first + 2, last + 2] } }
      selection = select(diff("app/models/thing.rb", "@@ -4 +4 @@"), translate: shifted)

      expect(selection.specs).to eq(["spec/double_spec.rb"])
    end

    it "selects every spec that ran the file for a hunk in load-time code" do
      selection = select(diff("app/models/thing.rb", "@@ -2 +2 @@"))

      expect(selection.specs).to eq(%w[spec/block_spec.rb spec/double_spec.rb])
    end

    it "reports a changed method no spec ran as untested" do
      selection = select(diff("app/models/thing.rb", "@@ -10 +10 @@"))

      expect(selection).to have_attributes(specs: [], untested: ["app/models/thing.rb:10-10"])
    end

    def new_file(path)
      <<~DIFF
        diff --git a/#{path} b/#{path}
        new file mode 100644
        --- /dev/null
        +++ b/#{path}
        @@ -0,0 +1 @@
      DIFF
    end

    it "selects a changed spec file and reports a new file as reached through what loads it" do
      selection = select(diff("spec/other_spec.rb", "@@ -1 +1 @@") + new_file("app/models/new.rb"))

      expect(selection).to have_attributes(
        specs: ["spec/other_spec.rb"],
        unmapped: [],
        untested: ["app/models/new.rb: new, selected through what loads it"],
      )
    end

    it "reports a new file loaded by convention as outside the map" do
      selection =
        select(
          new_file("config/initializers/100-new.rb") +
            new_file("plugins/chat/assets/javascripts/discourse/connectors/outlet/new.gjs") +
            new_file("frontend/discourse/app/instance-initializers/new.js"),
        )

      expect(selection.unmapped).to eq(
        %w[
          config/initializers/100-new.rb
          frontend/discourse/app/instance-initializers/new.js
          plugins/chat/assets/javascripts/discourse/connectors/outlet/new.gjs
        ],
      )
    end

    it "selects for a new file the specs that read the files beside it" do
      selection = select(new_file("spec/fixtures/banner.png"))

      expect(selection.specs).to eq(["spec/block_spec.rb"])
    end

    it "selects every spec that ran a file converted to TypeScript" do
      selection = select(<<~DIFF + new_file("frontend/discourse/app/thing.ts"))
        diff --git a/frontend/discourse/app/thing.js b/frontend/discourse/app/thing.js
        deleted file mode 100644
        --- a/frontend/discourse/app/thing.js
        +++ /dev/null
        @@ -1,20 +0,0 @@
      DIFF

      expect(selection).to have_attributes(
        specs: %w[spec/block_spec.rb spec/double_spec.rb],
        unmapped: [],
        untested: [],
      )
    end

    it "selects every spec that ran a renamed file the map knows by its new path" do
      selection = select(<<~DIFF)
        diff --git a/app/models/old_thing.rb b/app/models/thing.rb
        similarity index 80%
        rename from app/models/old_thing.rb
        rename to app/models/thing.rb
        --- a/app/models/old_thing.rb
        +++ b/app/models/thing.rb
        @@ -40 +40 @@
      DIFF

      expect(selection).to have_attributes(
        specs: %w[spec/block_spec.rb spec/double_spec.rb],
        unmapped: [],
      )
    end

    it "selects nothing for files the Tests workflow never runs" do
      selection =
        select(
          diff("migrations/lib/converter.rb", "@@ -1 +1 @@") +
            diff("script/bulk_import/base.rb", "@@ -1 +1 @@") + diff(".gitignore", "@@ -1 +1 @@") +
            diff("plugins/chat/.gitignore", "@@ -1 +1 @@") + diff("CODEOWNERS", "@@ -1 +1 @@") +
            diff(".rubocop.yml", "@@ -1 +1 @@"),
        )

      expect(selection).to have_attributes(specs: [], unmapped: [])
    end

    it "selects every spec that ran a renamed file" do
      selection = select(<<~DIFF)
        diff --git a/app/models/thing.rb b/app/models/renamed.rb
        similarity index 100%
        rename from app/models/thing.rb
        rename to app/models/renamed.rb
      DIFF

      expect(selection.specs).to eq(%w[spec/block_spec.rb spec/double_spec.rb])
    end

    it "selects for a hunk spanning a method and code outside it the specs of both" do
      selection = select(diff("app/models/thing.rb", "@@ -2,5 +2,5 @@"))

      expect(selection.specs).to eq(%w[spec/block_spec.rb spec/double_spec.rb])
    end

    it "includes whole-file readers alongside range callers and on both sides of a rename" do
      path = "plugins/one/assets/javascripts/item.js"
      moved = "plugins/one/assets/javascripts/moved.js"
      recorded =
        described_class.new(
          "specs" => %w[
            plugins/one/test/item-test.js
            plugins/two/spec/read_spec.rb
            spec/moved_spec.rb
          ],
          "reads" => {
            path => [1],
            moved => [2],
          },
          "files" => {
            path => {
              "methods" => [[1, 4]],
              "ranges" => [[1, 4, [0]]],
            },
          },
        )
      edit = TestImpact::Diff.parse(diff(path, "@@ -2 +2 @@"))
      rename = TestImpact::Diff.parse("diff --git a/#{path} b/#{moved}\n")

      expect(recorded.select(edit).specs).to match_array(recorded.specs.first(2))
      expect(recorded.select(rename).specs).to match_array(recorded.specs)
    end

    it "selects the specs that ran the innermost function a hunk falls in" do
      inner = select(diff("frontend/discourse/app/thing.js", "@@ -6 +6 @@"))
      outer = select(diff("frontend/discourse/app/thing.js", "@@ -15 +15 @@"))

      expect([inner.specs, outer.specs]).to eq(
        [["spec/double_spec.rb"], %w[spec/block_spec.rb spec/double_spec.rb]],
      )
    end

    it "selects the specs that read a changed setting or read the settings file" do
      selection = select(diff("config/site_settings.yml", "@@ -4 +4 @@"))

      expect(selection.specs).to eq(%w[spec/double_spec.rb spec/integrity_spec.rb])
    end

    it "reports a change to a settings category, which names no setting" do
      selection = select(diff("config/site_settings.yml", "@@ -1 +1 @@"))

      expect(selection).to have_attributes(
        specs: ["spec/integrity_spec.rb"],
        unmapped: ["config/site_settings.yml"],
      )
    end

    it "reports a change to a method boot ran" do
      selection = select(diff("lib/plugin/setup.rb", "@@ -3 +3 @@"))

      expect(selection).to have_attributes(specs: [], unmapped: ["lib/plugin/setup.rb"])
    end

    it "reports a change to the dependencies even when a spec read the file" do
      selection =
        select(
          diff("Gemfile.lock", "@@ -3 +3 @@") + diff("plugins/chat/package.json", "@@ -1 +1 @@"),
        )

      expect(selection).to have_attributes(
        specs: ["spec/integrity_spec.rb"],
        unmapped: %w[Gemfile.lock plugins/chat/package.json],
      )
    end

    it "selects for a gem update the specs that ran the gem, and the lockfile's readers" do
      # The dependency line under sanitize.
      selection = select(diff("Gemfile.lock", "@@ -8 +8 @@"))

      expect(selection).to have_attributes(
        specs: %w[spec/double_spec.rb spec/integrity_spec.rb],
        unmapped: [],
      )
    end

    it "selects only the lockfile's readers for a gem the suite never loaded" do
      selection = select(diff("Gemfile.lock", "@@ -6 +6 @@"))

      expect(selection).to have_attributes(specs: ["spec/integrity_spec.rb"], unmapped: [])
    end

    it "reports a gem that ran at boot or has a native extension, and other lockfile changes" do
      ["@@ -5 +5 @@", "@@ -9 +9 @@", "@@ -18 +18 @@", "@@ -21 +21 @@"].each do |hunk|
        expect(select(diff("Gemfile.lock", hunk)).unmapped).to eq(["Gemfile.lock"]), hunk
      end
    end

    it "selects the specs that looked up a changed English key or a key above it" do
      selection = select(diff("config/locales/server.en.yml", "@@ -3 +3 @@"))

      expect(selection.specs).to eq(%w[spec/block_spec.rb spec/double_spec.rb])
    end

    it "selects only the specs that used another locale for a change to its file" do
      french = select(diff("config/locales/server.fr.yml", "@@ -3 +3 @@"))
      german = select(diff("config/locales/server.de.yml", "@@ -3 +3 @@"))

      expect([french.specs, german.specs]).to eq([["spec/block_spec.rb"], []])
    end

    it "selects the specs that read a changed data file" do
      selection = select(diff("spec/fixtures/logo.png", "@@ -1 +1 @@"))

      expect(selection.specs).to eq(["spec/block_spec.rb"])
    end

    it "selects a changed QUnit test file" do
      selection = select(diff("plugins/chat/test/javascripts/thing-test.gjs", "@@ -1 +1 @@"))

      expect(selection.specs).to eq(["plugins/chat/test/javascripts/thing-test.gjs"])
    end

    it "selects nothing for test support and documentation no spec ran or read" do
      selection =
        select(
          diff("frontend/discourse/tests/helpers/thing.js", "@@ -1 +1 @@") +
            diff("docs/guide.md", "@@ -1 +1 @@") +
            diff("frontend/discourse/type-tests/thing-test.ts", "@@ -1 +1 @@") +
            diff("frontend/discourse/app/new.js", "@@ -1 +1 @@"),
        )

      expect(selection).to have_attributes(specs: [], unmapped: ["frontend/discourse/app/new.js"])
    end

    it "reports a deleted application module when browser coverage is missing" do
      selection = select(<<~DIFF)
        diff --git a/frontend/discourse/app/unused.js b/frontend/discourse/app/unused.js
        deleted file mode 100644
        --- a/frontend/discourse/app/unused.js
        +++ /dev/null
        @@ -1,3 +0,0 @@
      DIFF

      expect(selection).to have_attributes(
        specs: [],
        unmapped: ["frontend/discourse/app/unused.js"],
      )
    end

    it "selects every spec that ran a deleted file" do
      selection = select(<<~DIFF)
        diff --git a/app/models/thing.rb b/app/models/thing.rb
        deleted file mode 100644
        --- a/app/models/thing.rb
        +++ /dev/null
        @@ -1,11 +0,0 @@
      DIFF

      expect(selection.specs).to eq(%w[spec/block_spec.rb spec/double_spec.rb])
    end

    def new_migration(path, body)
      <<~DIFF + body.lines.map { |line| "+#{line}" }.join
        diff --git a/#{path} b/#{path}
        new file mode 100644
        --- /dev/null
        +++ b/#{path}
        @@ -0,0 +1,#{body.lines.size} @@
      DIFF
    end

    it "selects the specs that queried a table a migration changes" do
      selection = select(new_migration("db/migrate/20261104000000_add_thing.rb", <<~RUBY))
        class AddThing < ActiveRecord::Migration[8.0]
          def change
            add_column :posts, :thing, :integer
          end
        end
      RUBY

      expect(selection).to have_attributes(specs: ["spec/double_spec.rb"], unmapped: [])
    end

    it "selects the specs that queried a model's table a data migration changes" do
      selection =
        select(new_migration("plugins/chat/db/post_migrate/20261104000000_fix.rb", <<~RUBY))
        class Fix < ActiveRecord::Migration[8.0]
          def up
            Chat::Message.where(deleted_at: nil).update_all(thing: 1)
          end
        end
      RUBY

      expect(selection).to have_attributes(specs: ["spec/block_spec.rb"], unmapped: [])
    end

    it "reports a migration that names no table a spec queried" do
      selection = select(new_migration("db/migrate/20261104000000_create_widgets.rb", <<~RUBY))
        class CreateWidgets < ActiveRecord::Migration[8.0]
          def change
            create_table :widgets
          end
        end
      RUBY

      expect(selection).to have_attributes(
        specs: [],
        unmapped: ["db/migrate/20261104000000_create_widgets.rb"],
      )
    end

    it "selects nothing for the schema dump" do
      selection = select(diff("db/structure.sql", "@@ -10 +10 @@"))

      expect(selection).to have_attributes(specs: [], unmapped: [])
    end
  end

  describe "#seconds" do
    it "sums the recorded run time of the given spec files" do
      Dir.mktmpdir("test-impact") do |dir|
        map = build_map(dir)

        expect([map.seconds(["spec/double_spec.rb"]), map.seconds]).to eq([2.5, 4.0])
      end
    end
  end
end

RSpec.describe TestImpact::Diff do
  describe ".line_in" do
    # Two lines added after line 3, lines 10-11 replaced by 5, line 20 deleted.
    let(:diff) { [[3, 0, 4, 2], [10, 2, 12, 5], [20, 1, 24, 0]] }

    it "shifts a line by what changed above it" do
      lines = [2, 3, 4, 15, 25].map { |line| described_class.line_in(line, diff, :first) }

      expect(lines).to eq([2, 3, 6, 20, 29])
    end

    it "widens a line the diff changed to what replaced it" do
      expect(described_class.line_in(10, diff, :first)).to eq(12)
      expect(described_class.line_in(11, diff, :last)).to eq(16)
      expect(described_class.line_in(20, diff, :first)).to eq(24)
    end
  end

  describe ".translator" do
    it "moves hunks through the file's changes between two commits" do
      Dir.mktmpdir("test-impact-git") do |dir|
        git = ->(*args) { system("git", "-C", dir, *args, out: File::NULL, err: File::NULL) }
        git.("init", "--quiet")
        git.("config", "user.email", "test@example.com")
        git.("config", "user.name", "Test")
        write = ->(lines) { File.write(File.join(dir, "thing.rb"), lines.join("\n") + "\n") }
        write.((1..10).map { "line #{_1}" })
        git.("add", ".")
        git.("commit", "--quiet", "--no-gpg-sign", "-m", "base")
        base = `git -C #{dir} rev-parse HEAD`.strip
        write.(["new 1", "new 2", *(1..10).map { "line #{_1}" }])
        git.("commit", "--quiet", "--no-gpg-sign", "-am", "map")
        recorded = `git -C #{dir} rev-parse HEAD`.strip

        hunks =
          Dir.chdir(dir) { described_class.translator(base, recorded).call("thing.rb", [[5, 6]]) }

        expect(hunks).to eq([[7, 8]])
      end
    end
  end
end

RSpec.describe TestImpact::Job do
  let(:specs) do
    %w[
      spec/models/post_spec.rb
      spec/system/composer_spec.rb
      plugins/chat/spec/models/chat_message_spec.rb
      plugins/chat/spec/system/drawer_spec.rb
      plugins/poll/spec/system/poll_spec.rb
      plugins/discourse-events/spec/system/event_spec.rb
      frontend/discourse/tests/unit/lib/thing-test.js
      plugins/poll/test/javascripts/poll-test.gjs
      themes/horizon/spec/system/horizon_spec.rb
      tmp/themes/discourse-tag-icons/spec/system/icons_spec.rb
      themes/horizon/test/acceptance/card-test.gjs
      spec/deleted_spec.rb
    ]
  end

  def run(name, specs: self.specs, unmapped: [], recorded: self.specs, available: [])
    selection = TestImpact::Map::Selection.new(specs:, unmapped:, untested: [])
    described_class.new(name).run(
      selection,
      recorded:,
      available:,
      bundled: %w[chat poll],
      exists: ->(path) { path != "spec/deleted_spec.rb" },
    )
  end

  it "matches the core test loader's helpers exclusion only at the root" do
    Dir.mktmpdir do |root|
      helper = "frontend/discourse/tests/helpers/component-test.js"
      test = "frontend/discourse/tests/integration/helpers/component-test.js"
      [helper, test].each do |file|
        path = File.join(root, file)
        FileUtils.mkdir_p(File.dirname(path))
        FileUtils.touch(path)
      end
      expect(described_class.new("frontend/core").test_files(root)).to eq([test])
    end
  end

  it "includes unseen tests in their own jobs after external checkouts" do
    new_files = {
      "backend/core" => "spec/models/new_spec.rb",
      "backend/plugins" => "plugins/external/spec/model_spec.rb",
      "frontend/core" => "frontend/discourse/tests/unit/new-test.gts",
      "frontend/plugins" => "plugins/new/test/javascripts/new-test.ts",
      "frontend/themes" => "tmp/themes/new/test/unit/new-test.gjs",
      "system/themes" => "themes/new/spec/system/new_spec.rb",
      "system/official-plugins" => "plugins/external/spec/system/new_spec.rb",
      "system/chat" => "plugins/chat/spec/system/new_spec.rb",
      "system/core-plugins" => "plugins/poll/spec/system/new_spec.rb",
      "system/core" => "spec/system/new_spec.rb",
    }
    Dir.mktmpdir do |root|
      (new_files.values + specs).each do |file|
        path = File.join(root, file)
        FileUtils.mkdir_p(File.dirname(path))
        FileUtils.touch(path)
      end
      new_files.each do |name, file|
        available = described_class.new(name).test_files(root)
        expect(run(name, specs: [], available:).last).to eq([file]), name
      end
    end
  end

  it "deduplicates changed files and ignores removed files" do
    added = "spec/new_spec.rb"
    expect(
      run(
        "backend/core",
        specs: [added],
        available: [added, "spec/deleted_spec.rb"],
        recorded: specs.take(1),
      ).last,
    ).to eq([added])
  end

  it "applies the filter budget after adding unseen files" do
    available = 200.times.map { |index| "frontend/discourse/tests/unit/component-#{index}-test.js" }
    expect(run("frontend/core", specs: [], available:).first).to eq("full")
  end

  it "combines the two QUnit inventories and keeps selections from either suite" do
    job = "frontend/plugins-and-themes"
    plugin = "plugins/poll/test/javascripts/poll-test.gjs"
    theme = "themes/horizon/test/acceptance/card-test.gjs"
    external = "tmp/themes/example/test/card-test.gjs"

    expect(run(job).last).to contain_exactly(plugin, theme)
    expect(run(job, specs: [theme]).last).to eq([theme])
    expect(run(job, specs: [plugin], available: [external]).last).to contain_exactly(
      plugin,
      external,
    )
    expect(run(job, specs: []).first).to eq("none")
    expect(run(job, recorded: [plugin]).first).to eq("full")
    expect(run(job, recorded: [theme]).first).to eq("full")
  end

  it "gives each job the selected files it runs" do
    lists = {
      "backend/core" => ["spec/models/post_spec.rb"],
      "backend/plugins" => ["plugins/chat/spec/models/chat_message_spec.rb"],
      "system/core" => ["spec/system/composer_spec.rb"],
      "system/chat" => ["plugins/chat/spec/system/drawer_spec.rb"],
      "system/core-plugins" => ["plugins/poll/spec/system/poll_spec.rb"],
      "system/official-plugins" => ["plugins/discourse-events/spec/system/event_spec.rb"],
      "frontend/core" => ["frontend/discourse/tests/unit/lib/thing-test.js"],
      "frontend/plugins" => ["plugins/poll/test/javascripts/poll-test.gjs"],
      "system/themes" => %w[
        themes/horizon/spec/system/horizon_spec.rb
        tmp/themes/discourse-tag-icons/spec/system/icons_spec.rb
      ],
      "frontend/themes" => ["themes/horizon/test/acceptance/card-test.gjs"],
    }

    lists.each do |name, files|
      expect(run(name)).to match(["list", a_string_including("of the job's files"), files]), name
    end
  end

  it "runs a job whole when the selection is incomplete, and nothing when it selects none" do
    expect(run("backend/core", unmapped: ["Gemfile"]).first).to eq("full")
    expect(run("backend/core", specs: ["spec/system/composer_spec.rb"]).first).to eq("none")
  end

  it "limits QUnit paths separately for each plugin invocation" do
    files =
      %w[one two].flat_map do |plugin|
        (1..100).map { |id| "plugins/#{plugin}/test/javascripts/integration/feature-#{id}-test.js" }
      end

    expect(run("frontend/plugins", specs: files)).to match(
      ["list", a_string_including("of the job's files"), files],
    )
  end

  it "runs only the oversized plugin by directory" do
    files = (1..200).map { |id| "plugins/one/test/javascripts/feature-#{id}-test.js" }
    other = "plugins/two/test/javascripts/feature-test.js"

    expect(run("frontend/plugins", specs: files + [other])).to match(
      ["list", a_string_including("of the job's files"), ["plugins/one/test", other]],
    )
  end

  it "runs QUnit whole when the files are too many to filter by path" do
    tests =
      (1..200).map { |n| "frontend/discourse/tests/unit/lib/a-long-test-file-name-#{n}-test.js" }

    expect(run("frontend/core", specs: tests).first).to eq("full")
  end

  it "runs a job whole when the map records none of its tests" do
    recorded = specs - ["themes/horizon/test/acceptance/card-test.gjs"]

    expect(run("frontend/themes", recorded:)).to match(
      ["full", "the map records no tests for frontend/themes", []],
    )
  end
end
