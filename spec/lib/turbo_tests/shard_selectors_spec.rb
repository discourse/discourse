# frozen_string_literal: true

require_relative "../../../lib/turbo_tests"

RSpec.describe TurboTests do
  describe ".shard_selectors" do
    let(:base_dir) { "/work/discourse" }

    it "partitions unique files deterministically across shards without overlap or omission" do
      files = %w[
        spec/system/c_spec.rb
        spec/system/a_spec.rb
        spec/system/d_spec.rb
        spec/system/b_spec.rb
        spec/system/e_spec.rb
      ]

      shards =
        (1..3).map { |index| described_class.shard_selectors(files, index:, total: 3, base_dir:) }

      expect(shards).to eq(
        [
          %w[spec/system/a_spec.rb spec/system/d_spec.rb],
          %w[spec/system/b_spec.rb spec/system/e_spec.rb],
          %w[spec/system/c_spec.rb],
        ],
      )
      expect(shards.flatten.sort).to eq(files.sort)
    end

    it "deduplicates overlapping paths and relative variants before sharding" do
      files = %w[
        spec/system/a_spec.rb
        ./spec/system/a_spec.rb
        /work/discourse/spec/system/a_spec.rb
        spec/system/b_spec.rb
      ]

      shard1 = described_class.shard_selectors(files, index: 1, total: 2, base_dir:)
      shard2 = described_class.shard_selectors(files, index: 2, total: 2, base_dir:)

      expect(shard1).to eq(%w[spec/system/a_spec.rb])
      expect(shard2).to eq(%w[spec/system/b_spec.rb])
    end

    it "keeps multiple line and bracketed example id selectors for the same file in the same shard" do
      files = %w[
        spec/system/a_spec.rb:10
        spec/system/a_spec.rb:25
        spec/system/a_spec.rb[1:1]
        spec/system/a_spec.rb[1:1,1:2]
        spec/system/b_spec.rb:5
      ]

      shard1 = described_class.shard_selectors(files, index: 1, total: 2, base_dir:)
      shard2 = described_class.shard_selectors(files, index: 2, total: 2, base_dir:)

      expect(shard1).to eq(
        %w[
          spec/system/a_spec.rb:10
          spec/system/a_spec.rb:25
          spec/system/a_spec.rb[1:1]
          spec/system/a_spec.rb[1:1,1:2]
        ],
      )
      expect(shard2).to eq(%w[spec/system/b_spec.rb:5])
    end

    it "returns an empty array when the shard index exceeds the file count" do
      files = %w[spec/system/a_spec.rb spec/system/b_spec.rb]

      expect(described_class.shard_selectors(files, index: 3, total: 3, base_dir:)).to eq([])
    end

    it "rejects combining --ordered and --shard in bin/turbo_rspec" do
      _, err, status =
        Open3.capture3(
          "bin/turbo_rspec",
          "--ordered",
          "--shard=1/2",
          __FILE__,
          chdir: TurboTests::ROOT.to_s,
        )

      expect(status.exitstatus).to eq(1)
      expect(err).to include("Cannot combine --ordered and --shard.")
    end

    it "aborts when a shard selects no files in bin/turbo_rspec" do
      _, err, status =
        Open3.capture3("bin/turbo_rspec", "--shard=2/2", __FILE__, chdir: TurboTests::ROOT.to_s)

      expect(status.exitstatus).to eq(1)
      expect(err).to include("No spec files in shard 2/2.")
    end
  end
end
