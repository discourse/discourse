# frozen_string_literal: true

require "tmpdir"
require_relative "../../script/test_impact/incremental"

RSpec.describe TestImpact::Incremental do
  let(:one) { "plugins/a/spec/first_spec.rb" }
  let(:two) { "plugins/b/spec/second_spec.rb" }
  let(:new_spec) { "plugins/c/spec/new_spec.rb" }
  let(:source) { "plugins/a/lib/item.rb" }
  let(:image) { "sha256:#{"a" * 64}" }
  let(:previous) do
    recording(one => {}, two => { files: { source => [[20, 25]] }, settings: ["old"] })
  end
  let(:trial) { described_class.new(previous, [one, two, new_spec]) }

  def recording(entries)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "worker.gz")
      Zlib::GzipWriter.open(path) do |io|
        entries.each do |spec, fields|
          io.puts(JSON.generate({ spec:, files: {}, seconds: 1 }.merge(fields)))
        end
        io.puts(JSON.generate(methods: { source => [[1, 4], [20, 25]] }))
      end
      TestImpact::Map.build([path], branch: "main", image:)
    end
  end

  def plan(*paths)
    changes =
      paths.map do |path|
        TestImpact::Diff::Change.new(old_path: path, new_path: path, hunks: [[2, 2]])
      end
    trial.plan(changes, source: ->(_) {})
  end

  it "refreshes new specs and callers of ranges below a change in another plugin" do
    expect(plan(source)).to include(refresh: [two, new_spec], reuse: [one])
  end

  it "removes deleted specs and excludes other jobs" do
    inventory = [one, "spec/core_spec.rb", "plugins/b/spec/system/page_spec.rb"]
    result = described_class.new(previous, inventory).plan([], source: ->(_) {})
    expect(result).to include(reuse: [one], refresh: [])
  end

  it "falls back to recording everything outside the map or with an incompatible baseline" do
    expect(plan("Gemfile")).to include(mode: "full", refresh: [one, two, new_spec], reuse: [])
    expect(trial.checkout_plan(branch: "stable", image:)).to include(mode: "full", reason: /branch/)
    expect(trial.checkout_plan(branch: "main", image: nil)).to include(
      mode: "full",
      reason: /digest/,
    )
    expect(trial.checkout_plan(branch: "main", image:)).to include(mode: "full", reason: /commit/)
  end

  it "replaces changed rows and matches reused rows by path despite reassigned IDs" do
    full = recording(new_spec => {}, two => { settings: ["new"] }, one => {})
    result = trial.compare(plan(two), full)
    expect(result).to include(
      comparison: "simulation",
      reuse: [one],
      missing: [],
      extra: [],
      drift: {
      },
      reused_seconds: 1,
    )
  end

  it "distinguishes stale ranges from missing dependencies even if their counts match" do
    changed = { files: { source => [[20, 26]] }, settings: ["new"] }
    full = recording(two => changed, one => {}, new_spec => {})
    result = trial.compare(plan, full)
    counts = { "files" => 1, "settings" => 1 }
    expect(result[:drift]).to eq(two => { missing: counts, stale: counts })
  end

  it "recovers missing ranges and reads without dropping newly observed dependencies" do
    previous =
      recording(one => {}, two => { files: { source => [[20, 25]] }, reads: ["data.json"] })
    trial = described_class.new(previous, [one, two])
    fresh = recording(two => { files: { source => [[30, 35]] } })
    full =
      recording(
        one => {
        },
        two => {
          files: {
            source => [[20, 25], [30, 35]],
          },
          reads: ["data.json"],
        },
      )
    change = TestImpact::Diff::Change.new(old_path: two, new_path: two, hunks: [[1, 1]])
    refresh = trial.plan([change], source: ->(_) {})
    result = trial.compare(refresh, full, refreshed: fresh, tracked: [source, "data.json"])

    expect(result[:drift][two][:missing]).to eq("files" => 1, "reads" => 1)
    expect(result[:merged_drift]).to be_empty
  end

  it "reports excess retained ranges without carrying over previous lookup names" do
    full = recording(one => {}, two => {}, new_spec => {})
    result = trial.compare(plan(two), full, tracked: [source])

    expect(result[:drift]).to be_empty
    expect(result[:merged_drift][two][:stale]).to eq("files" => 1)
  end

  it "excludes changed, deleted, renamed and untracked dependencies from the merge" do
    files = [source, "deleted.rb", "old.rb", "new.rb", "external.rb"]
    previous =
      recording(one => {}, two => { files: files.to_h { |path| [path, [[20, 25]]] }, reads: files })
    trial = described_class.new(previous, [one, two])
    changes =
      [[source, source], ["deleted.rb", nil], %w[old.rb new.rb]].map do |old_path, new_path|
        TestImpact::Diff::Change.new(old_path:, new_path:, hunks: [])
      end
    refresh = trial.plan(changes, source: ->(_) {})
    full = recording(one => {}, two => {})
    result = trial.compare(refresh, full, tracked: [source, "new.rb"])

    expect(refresh[:refresh]).to eq([two])
    expect(result[:merged_drift]).to be_empty
  end

  it "reports absent full recordings separately from files missing in the candidate" do
    result = trial.compare(plan, recording(one => {}))
    expect(result).to include(extra: [two], unrecorded: [two, new_spec], missing: [])
  end

  it "does not start RSpec with no paths when all rows are reusable" do
    same = described_class.new(previous, [one, two])
    unchanged = same.plan([], source: ->(_) {})
    expect(same.rerecord(unchanged).specs).to be_empty
  end

  it "does not fill gaps in an independent subset recording from the full run" do
    full = recording(one => {}, two => {}, new_spec => {})
    subset = recording(two => { tables: ["items"] })
    result = trial.compare(plan(two), full, refreshed: subset)
    expect(result).to include(comparison: "independent", missing: [new_spec])
    expect(result[:drift]).to eq(two => { missing: {}, stale: { "tables" => 1 } })
    expect(result[:merged_drift]).to eq(result[:drift])
  end
end
