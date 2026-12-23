# frozen_string_literal: true

require_relative "incremental"

module TestImpact
  class Map
    # Numeric IDs are local to each recording. Project each index onto the
    # candidate's IDs without expanding millions of edges into recorder rows.
    def project(paths, offset:, excluding: [])
      ids = paths.each_with_index.to_h { |spec, id| [spec, id + offset] }
      remap = @specs.map { |spec| ids[spec] }
      project_ids = ->(list) { list.filter_map { |id| remap.fetch(id) }.sort }
      index =
        lambda { |entries| entries.transform_values(&project_ids).reject { |_, list| list.empty? } }

      files =
        @files
          .except(*excluding)
          .transform_values do |file|
            ranges =
              file["ranges"].filter_map do |first, last, callers|
                selected = project_ids.call(callers)
                [first, last, selected] if selected.any?
              end
            file.merge("ranges" => ranges)
          end
      misses = {}
      @missed_references.each do |id, references|
        next unless (target = remap.fetch(Integer(id)))
        remaining = references.except(*excluding)
        misses[target.to_s] = remaining if remaining.any?
      end
      {
        "files" => files,
        "missed_references" => misses,
        "css" => @data.fetch("css", {}).transform_values(&index).reject { |_, lines| lines.empty? },
        **@indexes.transform_values(&index),
      }
    end

    def dump_candidate(path)
      File.open(path, "wbx") do |io|
        Zlib::GzipWriter.wrap(io) { |gz| gz.write(JSON.generate(@data)) }
      end
    end

    # A partial browser recording can omit scripts seen in the previous run.
    # For Ruby, retain only the caller for whole-file fallbacks, never method hits.
    def missing_file_coverage(candidate, refresh, changed)
      eligible = (refresh - changed).to_set
      return {} if eligible.empty?
      eligible_specs = @specs.map { |spec| spec if eligible.include?(spec) }
      rows = Hash.new { |hash, spec| hash[spec] = [] }
      @files.each do |path, file|
        ruby = path.end_with?(".rb")
        next if !ruby && !JS_SOURCE.match?(path)
        next if changed.include?(path)
        ranges = candidate.dig("files", path, "ranges")
        next unless ranges&.any?
        observed = ranges.flat_map(&:last).uniq.map { |id| candidate["specs"].fetch(id) }.to_set
        file["ranges"].each do |first, last, callers|
          callers.each do |id|
            spec = eligible_specs.fetch(id)
            next if !spec || observed.include?(spec)
            if ruby
              rows[spec] << ["fallback", path]
              observed << spec
            elsif spec.include?("/system/") && spec.end_with?("_spec.rb")
              rows[spec] << ["files", path, first, last]
            end
          end
        end
      end
      rows
    end

    def refresh_from(previous, plan)
      reuse = previous.specs & plan.fetch(:reuse)
      refresh = specs & plan.fetch(:refresh)
      old = previous.project(reuse, offset: 0, excluding: plan.fetch(:changed))
      current = project(refresh, offset: reuse.size)
      result =
        @data.except("retained").merge(
          "incremental_base" => previous.commit,
          "specs" => reuse + refresh,
          "seconds" =>
            reuse.map { |path| previous.seconds([path]) } + refresh.map { |path| seconds([path]) },
          "missed_references" => old["missed_references"].merge(current["missed_references"]),
        )
      combine = ->(_, a, b) { a + b }
      INDEXES.each { |kind| result[kind] = old[kind].merge(current[kind], &combine) }
      result["css"] = old["css"].merge(current["css"]) { |_, a, b| a.merge(b, &combine) }
      result["files"] = old["files"].merge(current["files"]) do |_, a, b|
        ranges = {}
        (a["ranges"] + b["ranges"]).each do |first, last, ids|
          (ranges[[first, last]] ||= []).concat(ids)
        end
        {
          "methods" => (a["methods"] | b["methods"]).sort,
          "boot" => (a["boot"] | b["boot"]).sort,
          "ranges" => ranges.map { |range, ids| [*range, ids] }.sort,
        }
      end
      result["retained"] = previous.missing_file_coverage(result, refresh, plan.fetch(:changed))
      self.class.new(result)
    end
  end

  class Refresh < Incremental
    def initialize(previous, inventory)
      super(previous, inventory, job: nil)
    end

    def candidate(plan, fresh, head:, branch:, image:)
      raise "full recording required" unless plan[:mode] == "incremental" && @previous.commit
      @previous.check_environment!(branch:, image:)
      fresh.check_environment!(branch:, image:)
      unless fresh.commit == head && head.to_s.match?(/\A[0-9a-f]{40}\z/)
        raise "wrong recording commit"
      end
      missing = fresh.runnable_files(plan.fetch(:refresh) - fresh.specs)
      raise "missing refresh recording: #{missing.first}" if missing.any?

      fresh.refresh_from(@previous, plan)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  previous_path, inventory, fresh_path, output = ARGV
  abort "usage: refresh.rb PREVIOUS INVENTORY [FRESH OUTPUT]" if ARGV.size != 2 && ARGV.size != 4
  environment = { branch: ENV["TEST_IMPACT_BRANCH"], image: ENV["TEST_IMPACT_IMAGE"] }
  previous = TestImpact::Map.load(previous_path, retained: false) if File.file?(previous_path)
  trial = TestImpact::Refresh.new(previous, File.readlines(inventory, chomp: true))
  plan = trial.checkout_plan(**environment)
  puts JSON.pretty_generate(plan)
  if output
    abort "full recording required" unless plan[:mode] == "incremental"
    head = IO.popen(%w[git rev-parse HEAD], &:read).strip
    raise "cannot resolve HEAD" unless $?.success?
    fresh = TestImpact::Map.load(fresh_path, retained: false)
    candidate = trial.candidate(plan, fresh, head:, **environment)
    candidate.dump_candidate(output)
  end
end
