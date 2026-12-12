# frozen_string_literal: true

RSpec.describe PostAnalyzer do
  def elided(content)
    "<details class='elided'>\n<summary>···</summary>\n\n#{content}\n\n</details>"
  end

  it "counts links in elided content" do
    expect(PostAnalyzer.new(elided("[x](https://spam.example)"), nil).link_count).to eq(1)
  end

  it "counts attachments in elided content" do
    raw = elided("[x|attachment](#{Discourse.store.relative_base_url}/original/1X/x.zip)")

    expect(PostAnalyzer.new(raw, nil).attachment_count).to eq(1)
  end

  it "counts media in elided content" do
    raw = elided("![](https://spam.example/x.png)")

    expect(PostAnalyzer.new(raw, nil).embedded_media_count).to eq(1)
  end
end
