# frozen_string_literal: true

require_relative "../../script/test_impact/shadow"

RSpec.describe TestImpact::Shadow do
  def compare(failures, paths: [], mode: "list", retries: [], status: "failure")
    described_class.new(mode:, paths:).compare(status:, failures:, retries:)
  end

  it "matches RSpec locations and scoped IDs and keeps misses visible" do
    result =
      compare(
        %w[./spec/a_spec.rb:2 ./spec/a_spec.rb[1:3] ./spec/b_spec.rb:4],
        paths: ["spec/a_spec.rb"],
      )
    expect(result).to include(
      outcome: "partial",
      selected: ["spec/a_spec.rb"],
      missed: ["spec/b_spec.rb"],
    )
  end

  it "expands plugin directories and theme selections without matching other owners" do
    paths = %w[plugins/a/test tmp/themes/b/test/first-test.gjs]
    failures = %w[
      plugins/a/test/unit/item-test.js
      tmp/themes/b/test/other-test.js
      plugins/ab/test/unit/item-test.js
    ]
    expect(compare(failures, paths:)).to include(
      selected: failures.first(2),
      missed: failures.last(1),
    )
  end

  it "distinguishes a fallback from a predicted failure" do
    files = ["spec/example_spec.rb"]
    expect(compare(files, mode: "full")[:outcome]).to eq("fallback")
    expect(compare(files, paths: files)[:outcome]).to eq("caught")
    expect(compare(files, mode: "none")[:outcome]).to eq("missed")
  end

  it "excludes failures that cleared on retry" do
    retry_location = "./spec/flaky_spec.rb:123"
    expect(compare([retry_location], retries: [retry_location], status: "success")).to include(
      outcome: "passing",
      missed: [],
    )
  end

  it "does not claim a hit when a failure or prediction is unavailable" do
    expect(compare([])[:outcome]).to eq("inconclusive")
    expect(compare([nil, "spec/a_spec.rb"], paths: ["spec/a_spec.rb"])[:outcome]).to eq(
      "inconclusive",
    )
    expect(compare(["spec/a_spec.rb"], mode: nil)).to include(
      outcome: "inconclusive",
      files: ["spec/a_spec.rb"],
      missed: [],
    )
  end

  it "flags failures without a matching retry on a successful run" do
    expect(compare(["spec/a_spec.rb"], status: "success")[:outcome]).to eq("inconclusive")
  end
end
