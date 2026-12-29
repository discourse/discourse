# frozen_string_literal: true

describe HttpLanguageParser do
  it "returns the default locale when no language is matched" do
    expect(HttpLanguageParser.parse("")).to eq(SiteSetting.default_locale)
  end

  it "returns the matched locale when a language is matched" do
    expect(HttpLanguageParser.parse("en")).to eq("en")
  end

  it "returns the matched locale when a language and region are matched" do
    expect(HttpLanguageParser.parse("en-US")).to eq("en")
  end

  it "returns the matched locale regardless of dash or underscore usage" do
    expect(HttpLanguageParser.parse("zh-CN")).to eq("zh_CN")
    expect(HttpLanguageParser.parse("zh_CN")).to eq("zh_CN")
  end

  it "ignores languages listed after the maximum length" do
    header = ("x" * HttpLanguageParser::MAX_HEADER_LENGTH) + ",fr"

    expect(HttpLanguageParser.parse(header)).to eq(SiteSetting.default_locale)
  end

  it "returns the default locale when the value is not a string" do
    expect(HttpLanguageParser.parse(["fr"])).to eq(SiteSetting.default_locale)
  end

  it "returns the default locale when the header contains invalid UTF-8" do
    expect(HttpLanguageParser.parse("en\xC0\xA7")).to eq(SiteSetting.default_locale)
  end
end
