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

  it "omits only empty checkout-local browser jobs with a compatible map" do
    entries =
      %w[
        frontend/discourse/tests/unit/a-test.js
        spec/system/topic_spec.rb
        plugins/chat/spec/system/message_spec.rb
        plugins/poll/spec/system/poll_spec.rb
        plugins/external/spec/system/page_spec.rb
        spec/lib/core_spec.rb
      ].to_h { |name| [name, {}] }
    entries.each_key do |path|
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.touch(path)
    end
    git("add", ".")
    git("commit", "--no-gpg-sign", "-m", "recorded tests")
    build("baseline.gz", entries)
    FileUtils.touch("plugins/chat/spec/system/new_spec.rb")
    git("add", "plugins/chat/spec/system/new_spec.rb")
    git("commit", "--no-gpg-sign", "-m", "new browser test")
    args = [
      RbConfig.ruby,
      File.join(File.dirname(script), "ci_select"),
      "--map",
      "baseline.gz",
      "--base",
      "HEAD^1",
      "--empty-jobs",
    ]

    output, error, status = Open3.capture3(environment, *args)
    expect(status.success?).to eq(true), error
    expect(output.split).to contain_exactly("frontend/core", "system/core", "system/core-plugins")

    output, error, status = Open3.capture3(environment.merge("TEST_IMPACT_IMAGE" => ""), *args)
    expect(status.success?).to eq(true), error
    expect(output.strip).to be_empty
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
