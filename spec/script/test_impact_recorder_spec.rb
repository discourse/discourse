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
