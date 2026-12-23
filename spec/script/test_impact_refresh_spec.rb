# frozen_string_literal: true

require_relative "../../script/test_impact/refresh"

RSpec.describe TestImpact::Refresh do
  let(:environment) { { branch: "main", image: "sha256:#{"a" * 64}" } }
  let(:head) { "b" * 40 }
  let(:backend) { "spec/models/user_spec.rb" }
  let(:system_spec) { "plugins/a/spec/system/page_spec.rb" }
  let(:browser) { "plugins/b/test/javascripts/widget-test.js" }
  let(:style) { "plugins/a/assets/stylesheets/page.scss" }
  let(:script) { "plugins/a/assets/javascripts/widget.js" }
  let(:previous) do
    recording(
      "a" * 40,
      browser => {
        files: {
          script => [[10, 20]],
        },
        css: {
          style => [5],
        },
        settings: ["old"],
      },
      "spec/deleted_spec.rb" => {
        reads: ["deleted.json"],
      },
      system_spec => {
        css: {
          style => [8],
        },
        missed_references: {
          script => [21],
        },
      },
    )
  end
  let(:trial) { described_class.new(previous, [system_spec, backend, browser]) }
  let(:plan) do
    change = TestImpact::Diff::Change.new(old_path: browser, new_path: browser, hunks: [[1, 1]])
    trial.plan([change], source: ->(_) {})
  end

  def recording(commit, entries)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "worker.gz")
      Zlib::GzipWriter.open(path) do |io|
        entries.each do |spec, fields|
          io.puts(JSON.generate({ spec:, files: {}, seconds: 2 }.merge(fields)))
        end
      end
      TestImpact::Map.build([path], commit:, **environment)
    end
  end

  it "replaces refreshed rows, remaps reused rows and drops deleted files" do
    fresh =
      recording(
        head,
        backend => {
          reads: ["data.json"],
        },
        browser => {
          css: {
            style => [9],
          },
          settings: ["new"],
        },
      )
    expect(plan).to include(reuse: [system_spec], refresh: [browser, backend].sort)
    candidate = trial.candidate(plan, fresh, head:, **environment)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shadow.gz")
      candidate.dump_candidate(path)
      expect { candidate.dump_candidate(path) }.to raise_error(Errno::EEXIST)
      expect { TestImpact::Map.load(path) }.to raise_error(/shadow only/)
      map = TestImpact::Map.load(path, shadow: true)
      expect(map.commit).to eq(head)
      expect(map.specs).to contain_exactly(system_spec, backend, browser)
      expect(map.seconds).to eq(6)
      expect(map.css_callers(style, 5)).to be_empty
      expect(map.css_callers(style, 8)).to eq([system_spec])
      expect(map.css_callers(style, 9)).to eq([browser])
      expect(map.specs_covering([script, "deleted.json"])).to be_empty
      expect(map.backend_coverage([browser, backend])).to eq(
        browser => [%w[settings new]],
        backend => [%w[reads data.json]],
      )
      data = JSON.parse(Zlib::GzipReader.open(path, &:read))
      expect(data["missed_references"]).to eq("0" => { script => [21] })
    end
  end

  it "keeps prior Ruby callers only for whole-file fallback on unchanged inputs" do
    model = "app/models/user.rb"
    other = "spec/models/other_spec.rb"
    base = recording("a" * 40, backend => { files: { model => [[2, 5]] } }, other => {})
    fresh = recording(head, other => { files: { model => [[2, 5]] } }, backend => {})
    plan = { mode: "incremental", refresh: [backend, other], reuse: [], changed: [] }
    update = described_class.new(base, plan[:refresh])
    candidate = update.candidate(plan, fresh, head:, **environment)
    change = TestImpact::Diff::Change.new(old_path: model, new_path: model, hunks: [[12, 13]])
    expect(candidate.select([change]).specs).to contain_exactly(backend, other)
    expect(candidate.specs_covering([model])).to eq([other])
    [backend, model].each do |changed|
      map = update.candidate(plan.merge(changed: [changed]), fresh, head:, **environment)
      expect(map.select([change]).specs).to eq([other])
    end
    change.hunks = [[3, 3]]
    expect(candidate.select([change]).specs).to eq([other])
  end

  it "keeps missing scripts for unchanged system specs after a partial browser recording" do
    other = "spec/system/other_spec.rb"
    base = recording("a" * 40, system_spec => { files: { script => [[2, 5]] } }, other => {})
    fresh = recording(head, other => { files: { script => [[2, 5]] } }, system_spec => {})
    plan = { mode: "incremental", refresh: [system_spec, other], reuse: [], changed: [] }
    update = described_class.new(base, plan[:refresh])
    candidate = update.candidate(plan, fresh, head:, **environment)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shadow.gz")
      candidate.dump_candidate(path)
      saved = TestImpact::Map.load(path, shadow: true)
      expect(saved.specs_covering([script])).to contain_exactly(system_spec, other)
      expect(
        TestImpact::Map.load(path, shadow: true, retained: false).specs_covering([script]),
      ).to eq([other])
    end
    [system_spec, script].each do |changed|
      map = update.candidate(plan.merge(changed: [changed]), fresh, head:, **environment)
      expect(map.specs_covering([script])).to eq([other])
    end
  end

  it "replaces coverage for scripts still observed during refresh" do
    base = recording("a" * 40, system_spec => { files: { script => [[2, 5]] } })
    fresh = recording(head, system_spec => { files: { script => [[7, 9]] } })
    plan = { mode: "incremental", refresh: [system_spec], reuse: [], changed: [] }
    update = described_class.new(base, [system_spec])
    candidate = update.candidate(plan, fresh, head:, **environment)
    expect(candidate.backend_coverage([system_spec]).fetch(system_spec)).to eq(
      [["files", script, 7, 9]],
    )
  end

  it "invalidates cross-plugin CSS users and JS callers below an edit" do
    expect(previous.specs_covering([style])).to contain_exactly(system_spec, browser)
    expect(previous.specs_covering([script])).to eq([browser])
  end

  it "refuses to carry forward a missing refreshed spec" do
    fresh = recording(head, backend => {})
    expect { trial.candidate(plan, fresh, head:, **environment) }.to raise_error(
      /missing refresh recording/,
    )
  end

  it "requires the same environment and a recording at HEAD" do
    expect { trial.candidate(plan, previous, head:, **environment) }.to raise_error(
      /wrong recording commit/,
    )
    expect {
      trial.candidate(plan, previous, head:, **environment, branch: "other")
    }.to raise_error(/branch/)
    expect {
      trial.candidate(plan, previous, head:, **environment, image: "sha256:#{"b" * 64}")
    }.to raise_error(/digest/)
  end

  it "combines shared ranges, CSS hits and lookup keys without retaining old hits" do
    fields = { files: { script => [[2, 5]] }, css: { style => [11] }, reads: ["data.json"] }
    base = recording("a" * 40, browser => {}, system_spec => fields)
    update = described_class.new(base, [system_spec, browser])
    change = TestImpact::Diff::Change.new(old_path: browser, new_path: browser, hunks: [[1, 1]])
    refresh = update.plan([change], source: ->(_) {})
    fresh = recording(head, browser => fields)
    map = update.candidate(refresh, fresh, head:, **environment)
    expect(map.css_callers(style, 11)).to contain_exactly(system_spec, browser)
    expect(map.specs_covering([script])).to contain_exactly(system_spec, browser)
    expect(map.specs_covering(["data.json"])).to contain_exactly(system_spec, browser)
  end

  it "requires a full recording for an unmapped change" do
    change =
      TestImpact::Diff::Change.new(
        old_path: "lib/unseen.rb",
        new_path: "lib/unseen.rb",
        hunks: [[1, 1]],
      )
    fallback = trial.plan([change], source: ->(_) {})
    expect(fallback[:mode]).to eq("full")
    expect { trial.candidate(fallback, previous, head:, **environment) }.to raise_error(
      /full recording required/,
    )
  end
end
