# frozen_string_literal: true

RSpec.describe DiscourseWorkflows::NodeError do
  it "sanitizes explicitly rich errors without changing their plain message or summary" do
    html =
      '<strong onclick="alert(1)">Failure</strong><br><em>Try</em> <code>again</code>' \
        '<a href="/admin" title="Settings" target="_blank">Settings</a>' \
        '<a href="https://example.com">Help</a><a href="http://example.com">Docs</a>' \
        '<a href="javascript:alert(1)">Unsafe</a><a href="data:text/html,evil">Data</a>' \
        '<img src="x" onerror="alert(1)"><script>alert(1)</script><style>body { color: red }</style>'

    error = described_class.new("Failure [item 2]: Try again", summary: "Failure: Try again", html:)
    expect(error.message).to eq("Failure [item 2]: Try again")
    expect(error.summary).to eq("Failure: Try again")
    expect(error.html).to eq(
      "<strong>Failure</strong><br><em>Try</em> <code>again</code>" \
        '<a href="/admin" title="Settings">Settings</a>' \
        '<a href="https://example.com">Help</a><a href="http://example.com">Docs</a>' \
        "<a>Unsafe</a><a>Data</a>",
    )
  end

  it "keeps ordinary error markup as plain text" do
    body = '<img src="x" onerror="alert(1)">'

    error = described_class.new("HTTP request failed: #{body}")
    expect(error.message).to eq("HTTP request failed: #{body}")
    expect(error.html).to be_nil
  end

  it "falls back to plain text when sanitization removes all HTML content" do
    error = described_class.new("Failure", html: '<img src="x" onerror="alert(1)">')
    expect(error.message).to eq("Failure")
    expect(error.html).to be_nil
  end
end
