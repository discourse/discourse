# frozen_string_literal: true

RSpec.describe Blog::BlogTheme do
  fab!(:admin)
  fab!(:font, :upload)
  fab!(:logo, :upload)

  let(:attributes) { described_class.defaults.merge("name" => "Quiet draft") }
  let(:assets) { { "fonts/body.woff2" => font.id, "logo.png" => logo.id } }
  let(:theme) { create_blog_theme(attributes, user: admin, assets:) }

  def referenced_uploads
    UploadReference.where(target_type: "PluginStoreRow").pluck(:upload_id).tally
  end

  before { enable_blog! }

  describe "asset uploads" do
    it "are referenced by the draft, so they aren't cleaned up" do
      expect(theme["assets"]).to eq(assets)
      expect(referenced_uploads).to eq(font.id => 1, logo.id => 1)
    end

    it "stay with the draft through a manual edit" do
      revised = described_class.revise(theme, attributes.merge("name" => "Edited"), source: nil)

      expect(revised["assets"]).to eq(assets)
      expect(referenced_uploads).to eq(font.id => 1, logo.id => 1)
    end

    it "are replaced by the files a pull brings" do
      revised =
        described_class.revise(theme, attributes, source: nil, assets: { "logo.png" => logo.id })

      expect(revised["assets"]).to eq("logo.png" => logo.id)
      expect(referenced_uploads).to eq(logo.id => 1)
    end

    it "are referenced by an activated copy until it is pruned" do
      activate_blog_theme(theme, user: admin)
      expect(referenced_uploads).to eq(font.id => 2, logo.id => 2)

      activate_blog_theme(Blog::ThemePresets.default, user: admin)
      stub_const(described_class, :MAX_SNAPSHOTS, 0) { described_class.prune_snapshots }

      expect(referenced_uploads).to eq(font.id => 1, logo.id => 1)
    end

    it "are released when the draft is deleted" do
      described_class.destroy(theme)

      expect(referenced_uploads).to be_empty
    end
  end

  describe ".assets_of" do
    it "returns a draft's files, and none for a preset or a missing draft" do
      expect(described_class.assets_of(theme["id"])).to eq(assets)
      expect(described_class.assets_of("discourse-blog")).to eq({})
      expect(described_class.assets_of(nil)).to eq({})
    end
  end
end
