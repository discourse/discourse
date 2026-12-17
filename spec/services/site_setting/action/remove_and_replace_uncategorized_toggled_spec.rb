# frozen_string_literal: true

RSpec.describe SiteSetting::Action::RemoveAndReplaceUncategorizedToggled do
  let!(:uncategorized) { Category.find(SiteSetting.uncategorized_category_id) }

  def create_event(event_type, event_data = nil)
    UpcomingChangeEvent.create!(
      event_type:,
      upcoming_change_name: :remove_and_replace_uncategorized,
      event_data:,
    )
  end

  def snapshot(allow_uncategorized_topics:, default_composer_category: "")
    {
      allow_uncategorized_topics:,
      default_composer_category:,
      uncategorized_category_id: uncategorized.id,
    }
  end

  describe ".call" do
    it "converts the special category in place, pins it as the composer default and exempts it from definition topics" do
      described_class.call

      expect(SiteSetting.uncategorized_category_id).to eq(-1)
      expect(SiteSetting.allow_uncategorized_topics).to eq(false)
      expect(SiteSetting.default_composer_category).to eq(uncategorized.id.to_s)
      expect(uncategorized.reload.uncategorized?).to eq(false)
      expect(uncategorized.custom_fields[Category::SKIP_DEFINITION_CUSTOM_FIELD]).to eq(true)
    end

    it "leaves an explicit default_composer_category untouched" do
      other = Fabricate(:category)
      SiteSetting.default_composer_category = other.id.to_s

      described_class.call

      expect(SiteSetting.default_composer_category).to eq(other.id.to_s)
    end

    it "keeps a category holding even a trashed topic, without pinning it as the composer default" do
      Fabricate(:topic, category: uncategorized).trash!
      SiteSetting.allow_uncategorized_topics = false

      described_class.call

      expect(Category.exists?(uncategorized.id)).to eq(true)
      expect(SiteSetting.default_composer_category).to eq("")
    end

    context "when the site was not allowing uncategorized topics" do
      before { SiteSetting.allow_uncategorized_topics = false }

      it "removes the unused category instead of exposing it" do
        described_class.call

        expect(Category.exists?(uncategorized.id)).to eq(false)
      end

      it "preserves the legacy category ID for a retry when deletion fails" do
        original_provider = SiteSetting.provider
        SiteSetting.provider = SiteSettings::DbProvider.new(SiteSetting)
        SiteSetting.allow_uncategorized_topics = false
        CategoryDestroyer.stubs(:destroy).raises(ActiveRecord::RecordNotDestroyed)

        expect { described_class.call }.to raise_error(ActiveRecord::RecordNotDestroyed)
        expect(SiteSetting.uncategorized_category_id).to eq(uncategorized.id)
        expect(uncategorized.reload.custom_fields).not_to include(
          Category::SKIP_DEFINITION_CUSTOM_FIELD,
        )
      ensure
        SiteSetting.provider = original_provider
      end

      it "keeps an unused category that is the explicit composer default" do
        SiteSetting.allow_uncategorized_topics = true
        SiteSetting.default_composer_category = uncategorized.id.to_s
        SiteSetting.allow_uncategorized_topics = false

        described_class.call

        expect(SiteSetting.default_composer_category).to eq(uncategorized.id.to_s)
        expect(Category.exists?(uncategorized.id)).to eq(true)
      end

      it "removes a previously converted unused seed and can run again" do
        create_event(:automatically_promoted, snapshot(allow_uncategorized_topics: false))
        SiteSetting.uncategorized_category_id = -1

        expect { described_class.call }.to change { Category.exists?(uncategorized.id) }.to(false)
        expect { described_class.call }.not_to change { Category.count }
      end

      it "keeps a category an admin has renamed" do
        uncategorized.update!(name: "Lounge")

        described_class.call

        expect(Category.exists?(uncategorized.id)).to eq(true)
      end

      it "keeps a category whose permissions were changed" do
        Fabricate(:category_group, category: uncategorized, group: Group[:staff])

        described_class.call

        expect(Category.exists?(uncategorized.id)).to eq(true)
      end

      it "keeps a category that has subcategories" do
        create_event(:automatically_promoted, snapshot(allow_uncategorized_topics: false))
        SiteSetting.uncategorized_category_id = -1
        Fabricate(:category, parent_category: uncategorized)

        described_class.call

        expect(Category.exists?(uncategorized.id)).to eq(true)
      end
    end
  end
end
