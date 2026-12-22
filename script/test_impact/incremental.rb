# frozen_string_literal: true

require "tmpdir"
require_relative "map"

module TestImpact
  # The recording plan is a simulation. Only additive coverage goes into the CI map.
  class Incremental
    def initialize(previous, inventory, job: Job.new("backend/plugins"))
      @previous = previous
      @inventory = inventory.select { |path| !job || job.runs?(path, []) }.uniq.sort
    end

    def retained_coverage(full, branch:, image:)
      @previous.check_environment!(branch:, image:)
      full.check_environment!(branch:, image:)
      @previous.ensure_commit!
      commits = [@previous.commit, full.commit]
      raise "missing recording commit" unless full.commit

      tracked = git("ls-tree", "-rz", "--name-only", full.commit).split("\0").to_set
      tracked.subtract(git("diff", "--no-renames", "--name-only", "-z", *commits).split("\0"))
      previous = @previous.backend_coverage(@inventory)
      current = full.backend_coverage(previous.keys)
      current.each_with_object({}) do |(spec, edges), retained|
        extra = retainable(previous.fetch(spec) - edges, tracked)
        retained[spec] = extra if extra.any?
      end
    end

    def checkout_plan(branch:, image:)
      return fallback("missing baseline") unless @previous
      @previous.check_environment!(branch:, image:)
      commit = @previous.commit
      return fallback("missing recording commit") unless commit&.match?(/\A[0-9a-f]{40}\z/)

      # Include changes between the recording and the PR base. These ranges
      # are already in the previous map's coordinates, even in a shallow clone.
      diff = git("diff", "--no-renames", "--no-color", "-U0", commit, "HEAD")
      changes = Diff.parse(diff)
      paths = git("diff", "--no-renames", "--name-only", "-z", commit, "HEAD").split("\0")
      unless paths == changes.map { |c| c.old_path || c.new_path }
        return fallback("incomplete diff")
      end
      plan(changes, source: ->(path) { git("show", "#{commit}:#{path}") })
    rescue RuntimeError, SystemCallError => e
      fallback(e.message)
    end

    def plan(changes, source:)
      selection = @previous.select(changes, source:)
      return fallback("outside the map: #{selection.unmapped.first}") if selection.unmapped.any?

      # Even a hunk outside a method can shift every later range in its file.
      changed = changes.flat_map { |change| [change.old_path, change.new_path] }.compact.uniq
      callers = @previous.specs_covering(changed)
      reuse = (@inventory & @previous.specs) - selection.specs - callers
      return fallback("no reusable recordings") if reuse.empty?
      { mode: "incremental", refresh: @inventory - reuse, reuse: reuse.sort, changed: }
    end

    def rerecord(plan)
      paths = plan.fetch(:refresh)
      raise "no incremental plan" unless plan[:mode] == "incremental"
      return Map.build([]) if paths.empty?

      Dir.mktmpdir do |dir|
        env = {
          "TEST_IMPACT_RECORD" => "1",
          "TEST_IMPACT_RECORD_DIR" => dir,
          "LOAD_PLUGINS" => "1",
        }
        system(env, "bin/rspec", *paths, out: $stderr, exception: true)
        recordings = Dir["#{dir}/recording-*.jsonl.gz"]
        raise "no subset recording" if recordings.empty?
        Map.build(recordings)
      end
    end

    # In CI take the refreshed rows from the full run. A separate subset
    # recording can also be compared, to detect order or isolation effects.
    def compare(plan, full, refreshed: full, tracked: nil)
      actual = full.backend_coverage(@inventory)
      previous = @previous.backend_coverage(@inventory)
      fresh = refreshed.backend_coverage(plan.fetch(:refresh))
      candidate = previous.slice(*plan.fetch(:reuse)).merge(fresh)
      missing = actual.keys - candidate.keys
      unrecorded = full.runnable_files(@inventory - actual.keys)
      extra = candidate.keys - actual.keys
      # A separate run can miss lazy setup attributed to another spec. Only
      # carry over edges whose source coordinates we can verify in this tree.
      tracked ||= git("ls-tree", "-rz", "--name-only", "HEAD").split("\0")
      unchanged = tracked.to_set.subtract(plan.fetch(:changed))
      drift = {}
      merged_drift = {}
      (actual.keys & candidate.keys).each do |spec|
        expected = actual.fetch(spec)
        observed = candidate.fetch(spec)
        difference = drift_for(expected, observed)
        drift[spec] = difference if difference
        if fresh.key?(spec) && previous.key?(spec)
          retained = retainable(previous[spec], unchanged)
          difference = drift_for(expected, observed | retained)
        end
        merged_drift[spec] = difference if difference
      end
      plan.merge(
        comparison: refreshed.equal?(full) ? "simulation" : "independent",
        unrecorded:,
        previous: @previous.commit,
        current: full.commit,
        missing:,
        extra:,
        drift:,
        merged_drift:,
        reused_seconds: full.seconds(plan[:reuse]).round(2),
      )
    end

    private

    def retainable(edges, unchanged)
      edges.select { |kind, path| (kind == "files" || kind == "reads") && unchanged.include?(path) }
    end

    def fallback(reason)
      { mode: "full", reason:, refresh: @inventory, reuse: [] }
    end

    def git(*args)
      result = IO.popen(["git", *args], &:read)
      raise "git #{args.first} failed" unless $?.success?
      result
    end

    def drift_for(expected, observed)
      missing = expected - observed
      stale = observed - expected
      return if missing.empty? && stale.empty?
      { missing: missing.map(&:first).tally, stale: stale.map(&:first).tally }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  previous_path, full_path, option = ARGV
  if !(1..3).cover?(ARGV.size) || (option && option != "--rerun") || full_path == "--rerun"
    abort "usage: incremental.rb PREVIOUS [FULL [--rerun]]"
  end
  inventory = TestImpact::Job.new("backend/plugins").test_files
  environment = { branch: ENV["TEST_IMPACT_BRANCH"], image: ENV["TEST_IMPACT_IMAGE"] }
  previous = TestImpact::Map.load(previous_path, retained: false) if File.file?(previous_path)
  trial = TestImpact::Incremental.new(previous, inventory)
  result = trial.checkout_plan(**environment)
  if full_path && result[:mode] == "incremental"
    full = TestImpact::Map.load(full_path)
    full.check_environment!(**environment)
    head = IO.popen(%w[git rev-parse HEAD], &:read).strip
    raise "cannot resolve HEAD" unless $?.success?
    raise "wrong recording commit" unless full.commit == head
    subset = option == "--rerun" ? trial.rerecord(result) : full
    result = trial.compare(result, full, refreshed: subset)
  end
  puts JSON.pretty_generate(result)
  if (summary = ENV["GITHUB_STEP_SUMMARY"])
    File.open(summary, "a") do |io|
      io.puts "Plugin recording plan would refresh #{result[:refresh].size} files and reuse #{result[:reuse].size}."
      if result[:drift]
        io.puts "Coverage #{result[:comparison]} found #{result[:drift].size} files with changed dependencies, #{result[:missing].size} missing and #{result[:extra].size} extra."
        { replacement: result[:drift], merge: result[:merged_drift] }.each do |mode, differences|
          missing = differences.values.sum { |row| row[:missing].values.sum }
          stale = differences.values.sum { |row| row[:stale].values.sum }
          io.puts "With #{mode}, #{missing} dependencies were missing and #{stale} were extra."
        end
        if result[:unrecorded].any?
          io.puts "The full run lacked recordings for #{result[:unrecorded].size} expected files."
        end
      end
    end
  end
end
