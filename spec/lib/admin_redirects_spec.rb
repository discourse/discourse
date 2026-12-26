# frozen_string_literal: true

RSpec.describe AdminRedirects do
  let(:entries) do
    [
      { "from" => "/admin/api/keys", "to" => "/admin/features/api-keys/api-keys" },
      {
        "from" => "/admin/site_settings/category/all_results",
        "to" => "/admin/all-settings",
        "filter_words" => {
          "dependsOn" => "depends_on:",
        },
      },
      {
        "from" => "/admin/site_settings/category/:category_id",
        "to" => "/admin/all-settings?filter=category::category_id",
        "filter_words" => {
          "dependsOn" => "depends_on:",
        },
      },
      { "from" => "/admin/users/list/:filter", "to" => "/admin/features/users/:filter" },
    ]
  end

  before do
    described_class.reset!
    allow(described_class).to receive(:entries).and_return(entries)
  end

  after { described_class.reset! }

  it "redirects an old path, ignoring a trailing slash, and carries the query string" do
    expect(described_class.target_for("/admin/api/keys/", "username=sam&asc=true")).to eq(
      "/admin/features/api-keys/api-keys?username=sam&asc=true",
    )
  end

  it "fills a target's segments and query from the old path's segments" do
    expect(described_class.target_for("/admin/users/list/staff")).to eq(
      "/admin/features/users/staff",
    )
    expect(described_class.target_for("/admin/site_settings/category/required")).to eq(
      "/admin/all-settings?filter=category%3Arequired",
    )
  end

  it "keeps a segment as visited, backslashes included" do
    expect(described_class.target_for('/admin/users/list/\\0')).to eq('/admin/features/users/\\0')
  end

  it "prefers an exact entry and lets the visited query win over the target's" do
    expect(described_class.target_for("/admin/site_settings/category/all_results")).to eq(
      "/admin/all-settings",
    )
    expect(
      described_class.target_for("/admin/site_settings/category/required", "filter=title"),
    ).to eq("/admin/all-settings?filter=title")
  end

  it "turns filter words params into words of the filter" do
    expect(
      described_class.target_for(
        "/admin/site_settings/category/required",
        "dependsOn=chat_enabled&filter=title",
      ),
    ).to eq("/admin/all-settings?filter=depends_on%3Achat_enabled+title")
  end

  it "sends a link to one setting of an old settings page to All settings" do
    allow(described_class).to receive(:entries).and_call_original

    expect(described_class.target_for("/admin/config/spam", "filter=x&a=1")).to eq(
      "/admin/all-settings?filter=x",
    )
    expect(described_class.target_for("/admin/config/spam")).to eq("/admin/features/spam/settings")
  end

  it "has no target for other paths" do
    expect(described_class.target_for("/admin/api/keys/12")).to be_nil
    expect(described_class.target_for("/admin/users/list")).to be_nil
    expect(described_class.target_for("/admin/users/list/")).to be_nil
  end

  describe "core's entries" do
    before { allow(described_class).to receive(:entries).and_call_original }

    let(:core) { YAML.safe_load_file(described_class::CORE_FILE)["redirects"] }

    it "have a target each, from paths only once" do
      expect(core).to all(include("from", "to"))
      expect(core.map { _1["from"] }).to eq(core.map { _1["from"] }.uniq)
    end
  end
end
