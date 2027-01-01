# frozen_string_literal: true

RSpec.shared_context "with engines" do
  let(:onebox) { described_class.new(link) }
  let(:html) { onebox.to_html }
  let(:link) { @link }
  let(:uri) { defined?(@uri) ? @uri : link }

  before do
    fixture = defined?(@onebox_fixture) ? @onebox_fixture : described_class.onebox_name
    stub_request(:get, uri).to_return(status: 200, body: onebox_response(fixture))
  end
end

RSpec.shared_examples_for "an engine" do
  it "correctly matches the url" do
    onebox = Onebox::Matcher.new(link, { allowed_iframe_regexes: [/.*/] }).oneboxed
    expect(onebox).to be(described_class)
  end
end
