# frozen_string_literal: true

require "open3"
require "tmpdir"

RSpec.describe TurboTests do
  describe "bin/turbo_rspec" do
    let(:isolated_env) do
      {
        "DISCOURSE_TURBO_RSPEC_RETRY_AND_LOG_FLAKY_TESTS" => nil,
        "DISCOURSE_TEST_TELEMETRY" => nil,
      }
    end

    it "exits non-zero with --fail-if-no-files when exclusions leave no spec files" do
      Dir.mktmpdir do |directory|
        system_dir = File.join(directory, "spec", "system")
        FileUtils.mkdir_p(system_dir)
        File.write(File.join(system_dir, "example_spec.rb"), "")

        _, stderr, status =
          Open3.capture3(
            isolated_env,
            "bin/turbo_rspec",
            "--fail-if-no-files",
            "--exclude-pattern=*spec/system/*",
            File.join(directory, "spec"),
            chdir: Rails.root.to_s,
          )

        expect(status.exitstatus).to eq(1)
        expect(stderr).to include("No spec files found.")
      end
    end

    it "exits zero without --fail-if-no-files when exclusions leave no spec files" do
      Dir.mktmpdir do |directory|
        system_dir = File.join(directory, "spec", "system")
        FileUtils.mkdir_p(system_dir)
        File.write(File.join(system_dir, "example_spec.rb"), "")

        _, stderr, status =
          Open3.capture3(
            isolated_env,
            "bin/turbo_rspec",
            "--exclude-pattern=*spec/system/*",
            File.join(directory, "spec"),
            chdir: Rails.root.to_s,
          )

        expect(status.exitstatus).to eq(0)
        expect(stderr).not_to include("No spec files found.")
      end
    end
  end
end
