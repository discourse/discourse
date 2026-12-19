# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "zlib"

require_relative "../../script/test_impact/recorder"

RSpec.describe TestImpact::Recorder do
  it "keeps boot and between-group calls out of each group's coverage" do
    # Coverage is process-wide and the enclosing suite may itself be recording.
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/script/test_impact")
      FileUtils.cp(
        File.expand_path("../../script/test_impact/recorder.rb", __dir__),
        "#{dir}/script/test_impact",
      )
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
