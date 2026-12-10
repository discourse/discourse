# frozen_string_literal: true

require "open3"
require "tempfile"

RSpec.describe "ExampleCountAnnouncer" do
  def run_rspec(*args)
    Tempfile.create(%w[example_count_announcer .rb]) do |spec|
      spec.write(<<~RUBY)
        require #{File.expand_path("../helpers/example_count_announcer", __dir__).inspect}
        RSpec.configure { |config| ExampleCountAnnouncer.install(config) }

        RSpec.describe "announced run" do
          it("runs") { expect(true).to be(true) }
          it("runs too") { expect(true).to be(true) }
          it("is filtered out", filtered: true) { expect(true).to be(true) }
        end
      RUBY
      spec.flush

      Open3.capture2e("bin/rspec", "-O", File::NULL, "--tag", "~filtered", *args, spec.path)
    end
  end

  it "prints how many examples will run before the first result" do
    output, status = run_rspec

    expect(status.exitstatus).to eq(0), output
    expect(output).to match(/^Running 2 examples\n\.\.$/)
  end

  it "prints nothing in a turbo_rspec subprocess, which runs only part of the suite" do
    Tempfile.create(%w[example_count_announcer .rows]) do |rows|
      output, status =
        run_rspec(
          "-r",
          "./lib/turbo_tests",
          "--format",
          "TurboTests::JsonRowsFormatter",
          "--out",
          rows.path,
        )

      expect(status.exitstatus).to eq(0), output
      expect(File.read(rows.path)).to include('"type":"example_passed"')
      expect(output).not_to include("Running")
    end
  end
end
