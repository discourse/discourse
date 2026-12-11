# frozen_string_literal: true

RSpec.describe ExampleCountAnnouncer do
  let(:stdout) { StringIO.new }

  # RSpec adds this formatter to every run.
  let(:deprecation) { RSpec::Core::Formatters::DeprecationFormatter.new(StringIO.new, stdout) }

  def announce(*formatters)
    config = Struct.new(:formatters).new([*formatters, deprecation])
    notification = RSpec::Core::Notifications::StartNotification.new(3, 0)
    described_class.new(config).start(notification)
  end

  it "prints the example count before a progress run" do
    announce(RSpec::Core::Formatters::ProgressFormatter.new(stdout))

    expect(stdout.string).to eq("Running 3 examples\n")
  end

  it "prints the example count before a documentation run" do
    announce(RSpec::Core::Formatters::DocumentationFormatter.new(stdout))

    expect(stdout.string).to eq("Running 3 examples\n")
  end

  it "prints the example count before a profiled run" do
    announce(
      RSpec::Core::Formatters::ProgressFormatter.new(stdout),
      RSpec::Core::Formatters::ProfileFormatter.new(stdout),
    )

    expect(stdout.string).to eq("Running 3 examples\n")
  end

  it "prints the example count where the formatter writes its results" do
    file = StringIO.new
    announce(RSpec::Core::Formatters::DocumentationFormatter.new(file))

    expect(file.string).to eq("Running 3 examples\n")
    expect(stdout.string).to eq("")
  end

  it "stays quiet when another formatter's output could be on the same stream" do
    progress = RSpec::Core::Formatters::ProgressFormatter.new(stdout)
    performance = RspecPerformanceFormatter.new(stdout)

    announce(performance)
    announce(progress, performance)

    expect(stdout.string).to eq("")
  end
end
