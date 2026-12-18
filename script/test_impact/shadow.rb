# frozen_string_literal: true

require "json"

module TestImpact
  # Compare failed files with the paths the job would actually run, including
  # directory filters and the whole themes selected by themes:qunit_all_official.
  class Shadow
    def initialize(mode:, paths:)
      @mode = mode
      @paths = paths
    end

    def compare(status:, failures:, retries: [])
      failures = failures - retries
      files = failures.filter_map { |location| test_file(location) }.uniq.sort
      unknown = failures.count { |location| !test_file(location) }
      prediction = %w[none list full].include?(@mode)
      selected, missed = prediction ? files.partition { |file| selected?(file) } : [[], []]
      outcome =
        if !prediction || !%w[success failure].include?(status)
          "inconclusive"
        elsif status == "success" && failures.empty?
          "passing"
        elsif status == "success" || unknown.positive? || files.empty?
          "inconclusive"
        elsif @mode == "full"
          "fallback"
        elsif selected.empty?
          "missed"
        elsif missed.empty?
          "caught"
        else
          "partial"
        end
      {
        mode: @mode,
        status:,
        outcome:,
        files:,
        selected:,
        missed:,
        unknown:,
        retries:,
        paths: @paths,
      }
    end

    private

    def test_file(location)
      path = location.to_s.delete_prefix("./").sub(/(?::\d+|\[[\d:,]+\])\z/, "")
      path if path.end_with?("_spec.rb") || path.match?(/-test\.g?[jt]s\z/)
    end

    def selected?(file)
      return true if @mode == "full"
      return false unless @mode == "list"
      theme = file[%r{\A(?:tmp/)?themes/[^/]+/test/}]
      @paths.any? do |path|
        file == path || (path.end_with?("/test") && file.start_with?("#{path}/")) ||
          (theme && path.start_with?(theme))
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  mode = ENV["TEST_IMPACT_PREDICTION"]
  paths = mode == "list" ? File.readlines("tmp/test-impact-files.txt", chomp: true) : []
  failures =
    Dir["tmp/test-impact-failures-*.jsonl"].flat_map do |path|
      File.readlines(path).map { |line| JSON.parse(line).fetch("location") }
    end
  flaky = "tmp/turbo_rspec_flaky_tests.json"
  retries =
    (
      if File.exist?(flaky)
        JSON.parse(File.read(flaky)).map { |row| row.fetch("location_rerun_argument") }
      else
        []
      end
    )
  result = TestImpact::Shadow.new(mode:, paths:).compare(status: ARGV.fetch(0), failures:, retries:)
  result.merge!(
    job: ARGV.fetch(1),
    sha: ENV["GITHUB_SHA"],
    run: ENV["GITHUB_RUN_ID"],
    attempt: ENV["GITHUB_RUN_ATTEMPT"],
    map: ENV["TEST_IMPACT_MAP_RUN"],
  )
  File.write("tmp/test-impact-shadow.json", JSON.pretty_generate(result))
  puts "Shadow selection for #{result[:job]} was #{result[:outcome]} (#{mode || "no prediction"})."
  puts "Failing files included #{result[:selected].size}, missed #{result[:missed].size}, unresolved failures #{result[:unknown]}, retries cleared #{retries.size}."
end
