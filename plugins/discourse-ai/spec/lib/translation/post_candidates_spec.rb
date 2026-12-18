# frozen_string_literal: true

describe DiscourseAi::Translation::PostCandidates do
  before do
    SiteSetting.ai_translation_backfill_start_date = 1.day.ago.utc.to_date.iso8601
    SiteSetting.ai_translation_category_scope = "all"
    SiteSetting.ai_translation_categories = ""
  end

  describe ".get" do
    it "does not return bot posts" do
      post = Fabricate(:post, user: Discourse.system_user)

      expect(DiscourseAi::Translation::PostCandidates.get).not_to include(post)
    end

    describe "SiteSetting.ai_translation_include_bot_content" do
      it "includes bot posts when enabled" do
        SiteSetting.ai_translation_include_bot_content = true
        bot_post = Fabricate(:post, user: Discourse.system_user)
        regular_post = Fabricate(:post)

        posts = DiscourseAi::Translation::PostCandidates.get
        expect(posts).to include(bot_post)
        expect(posts).to include(regular_post)
      end
    end

    it "returns posts created on or after the backfill start date" do
      SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      start_date = DiscourseAi::Translation.backfill_start_at
      older_post = Fabricate(:post, created_at: start_date - 1.second)
      post_at_start_date = Fabricate(:post, created_at: start_date)
      newer_post = Fabricate(:post, created_at: start_date + 1.second)

      posts = described_class.get
      expect(posts).not_to include(older_post)
      expect(posts).to include(post_at_start_date, newer_post)
    end

    it "does not return deleted posts" do
      post = Fabricate(:post, deleted_at: Time.now)

      expect(DiscourseAi::Translation::PostCandidates.get).not_to include(post)
    end

    describe "category and PM filtering" do
      fab!(:target_category, :category)
      fab!(:non_target_category, :category)
      fab!(:group)
      fab!(:pm_post) { Fabricate(:post, topic: Fabricate(:private_message_topic)) }
      fab!(:group_pm_post) do
        Fabricate(:post, topic: Fabricate(:private_message_topic, allowed_groups: [group]))
      end
      fab!(:target_post) { Fabricate(:post, topic: Fabricate(:topic, category: target_category)) }
      fab!(:non_target_post) do
        Fabricate(:post, topic: Fabricate(:topic, category: non_target_category))
      end

      it "includes posts from private categories by default" do
        private_category = Fabricate(:private_category, group:)
        private_post = Fabricate(:post, topic: Fabricate(:topic, category: private_category))
        SiteSetting.ai_translation_personal_messages = "none"

        expect(DiscourseAi::Translation::PostCandidates.get).to include(private_post)
      end

      it "includes only posts from public categories when configured" do
        private_category = Fabricate(:private_category, group:)
        private_post = Fabricate(:post, topic: Fabricate(:topic, category: private_category))
        SiteSetting.ai_translation_category_scope = "public"
        SiteSetting.ai_translation_personal_messages = "none"

        posts = DiscourseAi::Translation::PostCandidates.get
        expect(posts).to include(target_post)
        expect(posts).not_to include(private_post)
      end

      it "includes posts from selected categories and subcategories" do
        subcategory = Fabricate(:category, parent_category: target_category)
        subcategory_post = Fabricate(:post, topic: Fabricate(:topic, category: subcategory))
        SiteSetting.ai_translation_category_scope = "include"
        SiteSetting.ai_translation_categories = target_category.id.to_s
        SiteSetting.ai_translation_personal_messages = "none"

        posts = DiscourseAi::Translation::PostCandidates.get
        expect(posts).to include(target_post, subcategory_post)
        expect(posts).not_to include(non_target_post)
      end

      it "excludes selected categories and subcategories" do
        subcategory = Fabricate(:category, parent_category: non_target_category)
        subcategory_post = Fabricate(:post, topic: Fabricate(:topic, category: subcategory))
        SiteSetting.ai_translation_category_scope = "exclude"
        SiteSetting.ai_translation_categories = non_target_category.id.to_s
        SiteSetting.ai_translation_personal_messages = "none"

        posts = DiscourseAi::Translation::PostCandidates.get
        expect(posts).to include(target_post)
        expect(posts).not_to include(non_target_post, subcategory_post, pm_post, group_pm_post)
      end

      it "includes group PMs but not personal PMs when pm_translation_scope is group" do
        SiteSetting.ai_translation_category_scope = "exclude"
        SiteSetting.ai_translation_categories = non_target_category.id.to_s
        SiteSetting.ai_translation_personal_messages = "group"

        posts = DiscourseAi::Translation::PostCandidates.get
        expect(posts).to include(target_post)
        expect(posts).not_to include(pm_post)
        expect(posts).to include(group_pm_post)
      end

      it "includes all PMs when pm_translation_scope is all" do
        SiteSetting.ai_translation_category_scope = "exclude"
        SiteSetting.ai_translation_categories = non_target_category.id.to_s
        SiteSetting.ai_translation_personal_messages = "all"

        posts = DiscourseAi::Translation::PostCandidates.get
        expect(posts).to include(target_post)
        expect(posts).to include(pm_post)
        expect(posts).to include(group_pm_post)
      end
    end
  end

  describe ".needs_localization" do
    fab!(:target_category, :category)

    before do
      SiteSetting.ai_translation_backfill_start_date = 100.days.ago.utc.to_date.iso8601
      SiteSetting.content_localization_supported_locales = "en|ja|de"
      SiteSetting.ai_translation_category_scope = "all"
      SiteSetting.ai_translation_categories = ""
      SiteSetting.ai_translation_personal_messages = "none"
    end

    it "returns [post_id, target_locale] pairs for posts needing localization" do
      post = Fabricate(:post, locale: "es", topic: Fabricate(:topic, category: target_category))

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).to include([post.id, "en"])
      expect(pairs).to include([post.id, "ja"])
      expect(pairs).to include([post.id, "de"])
    end

    it "excludes posts without a detected locale" do
      Fabricate(:post, locale: nil, topic: Fabricate(:topic, category: target_category))

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).to be_empty
    end

    it "excludes fully translated posts" do
      post = Fabricate(:post, locale: "es", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: post, locale: "en")
      Fabricate(:post_localization, post: post, locale: "ja")
      Fabricate(:post_localization, post: post, locale: "de")

      pairs = described_class.needs_localization(limit: 10)
      post_ids = pairs.map(&:first)
      expect(post_ids).not_to include(post.id)
    end

    it "returns only missing locale pairs for partially translated posts" do
      post = Fabricate(:post, locale: "es", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: post, locale: "en")

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).not_to include([post.id, "en"])
      expect(pairs).to include([post.id, "ja"])
      expect(pairs).to include([post.id, "de"])
    end

    it "excludes posts whose locale matches all target base locales" do
      SiteSetting.content_localization_supported_locales = "en"
      post = Fabricate(:post, locale: "en", topic: Fabricate(:topic, category: target_category))

      pairs = described_class.needs_localization(limit: 10)
      post_ids = pairs.map(&:first)
      expect(post_ids).not_to include(post.id)
    end

    it "handles base-locale deduplication (ja_JP localization covers ja target)" do
      post = Fabricate(:post, locale: "es", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: post, locale: "en")
      Fabricate(:post_localization, post: post, locale: "ja_JP")
      Fabricate(:post_localization, post: post, locale: "de_DE")

      pairs = described_class.needs_localization(limit: 10)
      post_ids = pairs.map(&:first)
      expect(post_ids).not_to include(post.id)
    end

    it "respects the limit parameter" do
      3.times do
        Fabricate(:post, locale: "es", topic: Fabricate(:topic, category: target_category))
      end

      pairs = described_class.needs_localization(limit: 2)
      expect(pairs.size).to eq(2)
    end

    it "returns empty when no locales are configured" do
      SiteSetting.content_localization_supported_locales = ""

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).to be_empty
    end
  end

  describe ".progress_summary" do
    fab!(:target_category, :category)

    before do
      SiteSetting.content_localization_supported_locales = "en_GB|fr"
      SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      SiteSetting.ai_translation_category_scope = "include_strict"
      SiteSetting.ai_translation_categories = target_category.id.to_s
      SiteSetting.ai_translation_personal_messages = "none"
    end

    it "counts eligible, fully translated, and undetected posts" do
      fully_translated_post =
        Fabricate(:post, locale: "en_US", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: fully_translated_post, locale: "fr")
      Fabricate(:post, locale: "en_US", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post, locale: nil, topic: Fabricate(:topic, category: target_category))

      expect(described_class.progress_summary).to eq(
        {
          target_type: "post",
          total_count: 3,
          translated_count: 1,
          needs_language_detection_count: 1,
        },
      )
    end

    it "handles non-supported source locales, variant localizations, and unsupported localizations" do
      # Source locale 'de' is not in supported locales (en_GB|fr), so it needs both en and fr.
      fully_translated_de =
        Fabricate(:post, locale: "de", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: fully_translated_de, locale: "en_US")
      Fabricate(:post_localization, post: fully_translated_de, locale: "fr_FR")

      # Two French variants still only cover one base locale, so this de post is incomplete.
      partial_de =
        Fabricate(:post, locale: "de", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: partial_de, locale: "fr_FR")
      Fabricate(:post_localization, post: partial_de, locale: "fr_CA")

      # Unsupported localization (es) does not count toward coverage.
      unsupported_only =
        Fabricate(:post, locale: "en_US", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: unsupported_only, locale: "es")

      expect(described_class.progress_summary).to eq(
        {
          target_type: "post",
          total_count: 3,
          translated_count: 1,
          needs_language_detection_count: 0,
        },
      )
    end

    it "counts native posts as translated when a single supported locale is configured" do
      SiteSetting.content_localization_supported_locales = "en_GB"
      Fabricate(:post, locale: "en_US", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post, locale: "fr", topic: Fabricate(:topic, category: target_category))

      expect(described_class.progress_summary).to eq(
        {
          target_type: "post",
          total_count: 2,
          translated_count: 1,
          needs_language_detection_count: 0,
        },
      )
    end

    it "includes empty-raw posts in progress counts while still excluding them from .get and .needs_localization" do
      SiteSetting.content_localization_supported_locales = "en_GB|fr"
      empty_post =
        Fabricate(:post, locale: "en_US", topic: Fabricate(:topic, category: target_category))
      empty_post.update_column(:raw, "")

      expect(described_class.progress_summary[:total_count]).to eq(1)
      expect(
        described_class.progress_details[:locales].find { |entry| entry[:locale] == "fr" }[
          :eligible_count
        ],
      ).to eq(1)
      expect(described_class.get).not_to include(empty_post)
      expect(described_class.needs_localization(limit: 10).map(&:first)).not_to include(
        empty_post.id,
      )
    end
  end

  describe ".progress_details" do
    fab!(:target_category, :category)

    before do
      SiteSetting.content_localization_supported_locales = "en_GB|fr"
      SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      SiteSetting.ai_translation_category_scope = "include_strict"
      SiteSetting.ai_translation_categories = target_category.id.to_s
      SiteSetting.ai_translation_personal_messages = "none"
    end

    it "returns translated, pending, and eligible counts per configured locale" do
      translated_post =
        Fabricate(:post, locale: "EN-US", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post_localization, post: translated_post, locale: "FR-fr")
      Fabricate(:post, locale: "en-US", topic: Fabricate(:topic, category: target_category))
      Fabricate(:post, locale: nil, topic: Fabricate(:topic, category: target_category))

      expect(described_class.progress_details).to eq(
        {
          target_type: "post",
          locales: [
            { locale: "en_GB", translated_count: 0, pending_count: 1, eligible_count: 1 },
            { locale: "fr", translated_count: 1, pending_count: 2, eligible_count: 3 },
          ],
        },
      )
    end
  end
end
