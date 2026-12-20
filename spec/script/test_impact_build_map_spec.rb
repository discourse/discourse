# frozen_string_literal: true

require "open3"
require "tmpdir"
require_relative "../../script/test_impact/map"

RSpec.describe TestImpact::Map do
  let(:script) { File.expand_path("../../script/test_impact/build_map", __dir__) }
  let(:environment) do
    { "TEST_IMPACT_BRANCH" => "main", "TEST_IMPACT_IMAGE" => "sha256:#{"a" * 64}" }
  end
  let(:first) { "plugins/a/spec/first_spec.rb" }
  let(:second) { "plugins/b/spec/second_spec.rb" }
  let(:source) { "item.rb" }

  def git(*args)
    system("git", *args, exception: true, out: File::NULL)
  end

  around do |example|
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        git("init", "--quiet")
        git("config", "user.email", "test@example.com")
        git("config", "user.name", "Test")
        [source, "data.json", "edit.rb", "old.rb"].each { |path| File.write(path, "original") }
        git("add", ".")
        git("commit", "--no-gpg-sign", "-m", "base")
        example.run
      end
    end
  end

  def build(out, entries, previous = nil, env: environment)
    Zlib::GzipWriter.open("recording-worker.jsonl.gz") do |io|
      io.puts(JSON.generate(methods: { source => [[1, 4], [20, 25]] }))
      entries.each { |spec, fields| io.puts(JSON.generate({ spec:, files: {} }.merge(fields))) }
    end
    stdout, stderr, status = Open3.capture3(env, RbConfig.ruby, script, ".", out, *Array(previous))
    raise stdout + stderr unless status.success?
    described_class.load(out)
  end

  it "adds only unchanged tracked dependencies to surviving plugin backend specs for one generation" do
    old = {
      files: {
        source => [[20, 25]],
        "edit.rb" => [[1, 2]],
      },
      reads: %w[data.json old.rb new.rb external.rb],
      settings: ["old"],
    }
    core = "spec/core_spec.rb"
    system_spec = "plugins/a/spec/system/page_spec.rb"
    build(
      "prior.gz",
      { first => old, core => old, system_spec => old, "plugins/a/spec/gone_spec.rb" => old },
    )
    git("mv", "old.rb", "new.rb")
    File.write("edit.rb", "changed")
    git("commit", "--no-gpg-sign", "-am", "change sources")
    entries = {
      second => {
        files: {
          source => [[1, 4]],
        },
      },
      core => {
      },
      first => {
      },
      system_spec => {
      },
    }

    map = build("current.gz", entries, "prior.gz")

    expect(map.specs).to match_array(entries.keys)
    expect(map.backend_coverage(map.specs)).to eq(
      first => [["files", source, 20, 25], %w[reads data.json]],
      second => [["files", source, 1, 4]],
      core => [],
      system_spec => [],
    )
    change = TestImpact::Diff::Change.new(old_path: source, new_path: source, hunks: [[21, 21]])
    expect(map.select([change]).specs).to eq([first])
    next_map = build("next.gz", entries, "current.gz")
    expect(next_map.specs_covering([source, "data.json"])).to eq([second])
  end

  it "preserves broad selection when only a retained range covers a top-level edit" do
    build("prior.gz", { first => { files: { source => [[10, 10]] } } })
    map =
      build("current.gz", { first => {}, second => { files: { source => [[1, 4]] } } }, "prior.gz")
    change = TestImpact::Diff::Change.new(old_path: source, new_path: source, hunks: [[10, 10]])

    expect(map.select([change]).specs).to contain_exactly(first, second)
  end

  it "does not use a retained read as proof that an unmapped file is covered" do
    build("prior.gz", { first => { reads: ["data.json"] } })
    map = build("current.gz", { first => {} }, "prior.gz")
    change =
      TestImpact::Diff::Change.new(old_path: "data.json", new_path: "data.json", hunks: [[1, 1]])

    expect(map.select([change]).unmapped).to eq(["data.json"])
  end

  it "keeps fresh coverage when the baseline is incompatible or corrupt" do
    build("prior.gz", { first => { reads: ["data.json"] } })
    entries = { first => {}, second => { reads: ["data.json"] } }
    env = environment.merge("TEST_IMPACT_BRANCH" => "other")
    expect(build("current.gz", entries, "prior.gz", env:).specs_covering(["data.json"])).to eq(
      [second],
    )
    File.write("prior.gz", "invalid")
    expect(build("current.gz", entries, "prior.gz").specs_covering(["data.json"])).to eq([second])
  end
end
