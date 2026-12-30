# frozen_string_literal: true

RSpec.describe DiscoursePolicy::PolicyMarkup do
  before { enable_current_plugin }

  describe ".tag_count" do
    it "counts tags however they are written" do
      raw = <<~MD
        [policy group=team]
        [POLICY x=&#10; group=team]
        \\[policy group=team\\]
        &#91;policy group=team&#93; &#xD800;
        &lbrack;policy group=team&rbrack;
        `[policy=x group=team]`
        [Policy document](https://example.com)
      MD

      expect(described_class.tag_count(raw)).to eq(6)
    end
  end
end
