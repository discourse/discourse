# frozen_string_literal: true

RSpec.describe ExampleCountAnnouncer do
  let(:output) { StringIO.new }

  # RSpec adds this formatter to every run.
  let(:deprecation) { RSpec::Core::Formatters::DeprecationFormatter.new(StringIO.new, output) }

  def announce(*formatters)
    config = Struct.new(:formatters, :output_stream).new([*formatters, deprecation], output)
    notification = RSpec::Core::Notifications::StartNotification.new(3, 0)
    described_class.new(config).start(notification)
    output.string
  end

  it "prints the example count before a progress run" do
    progress = RSpec::Core::Formatters::ProgressFormatter.new(output)

    expect(announce(progress)).to eq("Running 3 examples\n")
  end

  it "prints the example count before a documentation run" do
    documentation = RSpec::Core::Formatters::DocumentationFormatter.new(output)

    expect(announce(documentation)).to eq("Running 3 examples\n")
  end

  it "stays quiet when another formatter's output could be on the same stream" do
    progress = RSpec::Core::Formatters::ProgressFormatter.new(output)
    performance = RspecPerformanceFormatter.new(output)

    expect(announce(performance)).to eq("")
    expect(announce(progress, performance)).to eq("")
  end
end
