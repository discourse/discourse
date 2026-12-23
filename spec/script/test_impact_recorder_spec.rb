# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "zlib"

require_relative "../../script/test_impact/recorder"
require_relative "../../script/test_impact/map"
require_relative "../../script/test_impact/plugin_dependencies"

RSpec.describe TestImpact::Recorder do
  def copy_recorder(dir)
    FileUtils.mkdir_p("#{dir}/script/test_impact")
    %w[recorder plugin_dependencies].each do |name|
      FileUtils.cp(
        File.expand_path("../../script/test_impact/#{name}.rb", __dir__),
        "#{dir}/script/test_impact",
      )
    end
  end

  it "tracks warm color transformation lookups only in shadow selection" do
    Dir.mktmpdir do |dir|
      copy_recorder(dir)
      FileUtils.mkdir_p("#{dir}/app/models")
      File.write("#{dir}/colors.scss", "$color: red;")
      File.write("#{dir}/app/models/color_scheme.rb", <<~RUBY)
        class ColorScheme
          COLOR_TRANSFORMATION_FILE = File.expand_path("colors.scss")
          def self.color_transformation_variables
            @variables ||= File.readlines(COLOR_TRANSFORMATION_FILE)
          end
        end
      RUBY
      script = <<~RUBY
        require "pathname"
        require_relative "script/test_impact/recorder"
        recorder = TestImpact::Recorder.start
        require_relative "app/models/color_scheme"
        recorder.hook_reads
        %w[cold warm other].each do |name|
          recorder.reset
          ColorScheme.color_transformation_variables unless name == "other"
          recorder.record("spec/\#{name}_spec.rb")
        end
        recorder.finish
      RUBY
      output, status =
        Open3.capture2e(
          { "TEST_IMPACT_RECORD_DIR" => dir },
          RbConfig.ruby,
          "-e",
          script,
          chdir: dir,
        )
      expect(status).to be_success, output
      map = TestImpact::Map.build(Dir["#{dir}/*.gz"])
      change = TestImpact::Diff::Change.new(old_path: "colors.scss", new_path: "colors.scss")
      expect(map.select([change]).specs).to eq(["spec/cold_spec.rb"])
      expect(map.specs_covering(["colors.scss"])).to contain_exactly(
        "spec/cold_spec.rb",
        "spec/warm_spec.rb",
      )
      expect(map.select([change], scope_stylesheets: true).specs).to contain_exactly(
        "spec/cold_spec.rb",
        "spec/warm_spec.rb",
      )
    end
  end

  it "separates stylesheet cache hashing from direct reads of the same stylesheet" do
    Dir.mktmpdir do |dir|
      copy_recorder(dir)
      FileUtils.mkdir_p("#{dir}/lib/stylesheet")
      File.write("#{dir}/theme.scss", ".class {}")
      File.write("#{dir}/lib/stylesheet/manager.rb", <<~RUBY)
        def fs_assets_hash
          ["theme.scss"].map { |path| File.read(path) }
        end
      RUBY
      script = <<~RUBY
        require "pathname"
        require_relative "script/test_impact/recorder"
        recorder = TestImpact::Recorder.start
        require_relative "lib/stylesheet/manager"
        recorder.hook_reads
        recorder.reset
        fs_assets_hash
        recorder.record("spec/first_spec.rb")
        recorder.reset
        fs_assets_hash
        File.read("theme.scss")
        recorder.record("spec/direct_spec.rb")
        recorder.reset
        recorder.record("spec/lib/stylesheet/manager_spec.rb")
        recorder.reset
        recorder.record("spec/system/page_spec.rb")
        recorder.finish
      RUBY
      output, status =
        Open3.capture2e(
          { "TEST_IMPACT_RECORD_DIR" => dir },
          RbConfig.ruby,
          "-e",
          script,
          chdir: dir,
        )
      expect(status).to be_success, output
      map = TestImpact::Map.build(Dir["#{dir}/*.gz"])
      map.dump("#{dir}/map.gz")
      map = TestImpact::Map.load("#{dir}/map.gz")
      change = TestImpact::Diff::Change.new(old_path: "theme.scss", new_path: "theme.scss")
      expect(map.specs_covering(["theme.scss"])).to contain_exactly(
        "spec/first_spec.rb",
        "spec/direct_spec.rb",
      )
      expect(map.backend_coverage(["spec/first_spec.rb"]).values.first).to include(
        %w[stylesheet_hash_reads theme.scss],
      )
      expect(map.select([change]).unmapped).to be_empty
      expect(map.select([change]).specs).to contain_exactly(
        "spec/system/page_spec.rb",
        "spec/first_spec.rb",
        "spec/direct_spec.rb",
      )
      expect(map.select([change], scope_stylesheets: true).specs).to contain_exactly(
        "spec/system/page_spec.rb",
        "spec/lib/stylesheet/manager_spec.rb",
        "spec/direct_spec.rb",
      )
    end
  end

  it "only excludes transitive system callers that skipped a multiline reference in every group" do
    Dir.mktmpdir do |dir|
      copy_recorder(dir)
      %w[one two three].each { |name| FileUtils.mkdir_p("#{dir}/plugins/#{name}") }
      File.write("#{dir}/plugins/one/plugin.rb", "module One\nend")
      File.write("#{dir}/plugins/two/plugin.rb", "module Two\n  VALUE = 1\nend\nOne::Item")
      File.write("#{dir}/plugins/three/plugin.rb", <<~RUBY)
        def guarded(enabled)
          return unless enabled
          @value ||=
            Two::VALUE
        end
      RUBY
      script = <<~RUBY
        require_relative "script/test_impact/recorder"
        module Two
          VALUE = 1
        end
        recorder = TestImpact::Recorder.start
        require_relative "plugins/three/plugin"
        [["skip", false], ["both", false], ["hit", true], ["both", true]].each do |name, enabled|
          recorder.reset
          guarded(enabled)
          recorder.record("plugins/three/spec/system/\#{name}_spec.rb")
        end
        recorder.finish
      RUBY
      output, status =
        Open3.capture2e(
          { "TEST_IMPACT_RECORD_DIR" => dir },
          RbConfig.ruby,
          "-e",
          script,
          chdir: dir,
        )
      expect(status).to be_success, output
      Zlib::GzipWriter.open("#{dir}/dependencies.gz") do |gz|
        gz.puts(JSON.generate(TestImpact::PluginDependencies.scan(dir)))
      end
      TestImpact::Map.build(Dir["#{dir}/*.gz"]).dump("#{dir}/map.gz")
      map = TestImpact::Map.load("#{dir}/map.gz")
      changes = [TestImpact::Diff::Change.new(new_path: "plugins/one/lib/item.rb")]

      expect(map.select(changes).specs.size).to eq(3)
      prediction = map.select(changes, scope_system: true)
      expect(prediction.unmapped).to be_empty
      expect(prediction.specs).to contain_exactly(
        "plugins/three/spec/system/hit_spec.rb",
        "plugins/three/spec/system/both_spec.rb",
      )
    end
  end

  it "keeps boot and between-group calls out of each group's coverage" do
    # Coverage is process-wide and the enclosing suite may itself be recording.
    Dir.mktmpdir do |dir|
      copy_recorder(dir)
      File.write("#{dir}/example.rb", <<~RUBY)
        def boot_call = 1
        def first_call = 2
        def between_groups = 3
        def second_call = 4
      RUBY
      script = <<~RUBY
        require_relative "script/test_impact/recorder"
        recorder = TestImpact::Recorder.start
        require_relative "example"
        boot_call
        recorder.reset
        first_call
        recorder.record("first_spec.rb")
        between_groups
        recorder.reset
        second_call
        recorder.record("second_spec.rb")
        recorder.finish
      RUBY
      output, status =
        Open3.capture2e(
          { "TEST_IMPACT_RECORD_DIR" => "#{dir}/subset" },
          RbConfig.ruby,
          "-e",
          script,
          chdir: dir,
        )
      expect(status).to be_success, output

      recording = Dir["#{dir}/subset/*.jsonl.gz"].fetch(0)
      first, second, summary =
        Zlib::GzipReader.open(recording) { |io| io.map { |line| JSON.parse(line) } }
      expect(first["files"]["example.rb"]).to eq([[2, 2]])
      expect(second["files"]["example.rb"]).to eq([[4, 4]])
      expect(summary["boot"]["example.rb"]).to eq([[1, 1]])
    end
  end
end
