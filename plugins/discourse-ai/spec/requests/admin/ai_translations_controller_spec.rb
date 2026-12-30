# frozen_string_literal: true

describe DiscourseAi::Admin::AiTranslationsController do
  fab!(:admin)
  fab!(:user)

  before do
    enable_current_plugin
    assign_fake_provider_to(:ai_default_llm_model)
  end

  describe "#show" do
    context "when logged in as admin" do
      before do
        sign_in(admin)
        SiteSetting.discourse_ai_enabled = true
        SiteSetting.ai_translation_enabled = true
        SiteSetting.content_localization_supported_locales = "en|fr|es"
      end

      it "returns base configuration data without progress" do
        SiteSetting.ai_translation_backfill_start_date = "2026-07-01"
        SiteSetting.ai_translation_backfill_hourly_rate = 100

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json.keys).to contain_exactly(
          "enabled",
          "translation_enabled",
          "hourly_rate",
          "backfill_start_date",
          "backfill_enabled",
        )
        expect(json["enabled"]).to eq(true)
        expect(json["translation_enabled"]).to eq(true)
        expect(json["hourly_rate"]).to eq(100)
        expect(json["backfill_start_date"]).to eq("2026-07-01")
        expect(json["backfill_enabled"]).to be_in([true, false])

        expect(json).not_to have_key("translation_progress")
        expect(json).not_to have_key("total")
        expect(json).not_to have_key("posts_with_detected_locale")
      end

      it "keeps the AI flag enabled without supported locales or reader visibility" do
        SiteSetting.content_localization_supported_locales = ""
        SiteSetting.content_localization_enabled = false

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to include("translation_enabled" => true, "enabled" => false)
      end

      it "returns translation_enabled field" do
        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json["translation_enabled"]).to eq(true)

        SiteSetting.ai_translation_enabled = false

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json["translation_enabled"]).to eq(false)
      end

      it "correctly indicates if backfill is enabled" do
        SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
        SiteSetting.ai_translation_backfill_hourly_rate = 30

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["backfill_enabled"]).to eq(true)

        SiteSetting.ai_translation_backfill_hourly_rate = 0

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["backfill_enabled"]).to eq(false)

        SiteSetting.ai_translation_backfill_hourly_rate = 30
        SiteSetting.ai_translation_backfill_start_date = ""

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["backfill_enabled"]).to eq(false)
      end

      it "correctly indicates if feature is enabled" do
        SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["enabled"]).to eq(true)

        SiteSetting.ai_translation_backfill_start_date = ""

        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["enabled"]).to eq(true)
      end
    end

    context "when not logged in as admin" do
      it "returns 404 for anonymous users" do
        get "/admin/plugins/discourse-ai/ai-translations.json"
        expect(response.status).to eq(404)
      end

      it "returns 404 for regular users" do
        sign_in(user)
        get "/admin/plugins/discourse-ai/ai-translations.json"
        expect(response.status).to eq(404)
      end
    end

    context "when plugin is disabled" do
      before do
        sign_in(admin)
        SiteSetting.discourse_ai_enabled = false
      end

      it "returns 404" do
        get "/admin/plugins/discourse-ai/ai-translations.json"
        expect(response.status).to eq(404)
      end
    end

    context "when AI translation is disabled" do
      before do
        sign_in(admin)
        SiteSetting.discourse_ai_enabled = true
        SiteSetting.ai_translation_enabled = false
      end

      it "still returns data but with enabled flag set to false" do
        get "/admin/plugins/discourse-ai/ai-translations.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["enabled"]).to eq(false)
      end
    end
  end

  describe "#progress" do
    context "when logged in as admin" do
      before do
        sign_in(admin)
        Discourse.redis.flushdb
        Discourse.cache.clear
        Jobs::RefreshAiTranslationProgress.jobs.clear
        SiteSetting.discourse_ai_enabled = true
        SiteSetting.ai_translation_enabled = true
        SiteSetting.content_localization_supported_locales = "en|fr"
        SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      end

      it "returns computing status and enqueues a refresh job on cold cache without querying" do
        queries =
          track_sql_queries { get "/admin/plugins/discourse-ai/ai-translations/progress.json" }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(
          { "status" => "computing", "cached_at" => nil, "targets" => [] },
        )
        expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
        expect(queries.grep(/post_localizations|topic_localizations/)).to be_empty
      end

      it "serves the cached overview with a blank backfill date" do
        SiteSetting.ai_translation_backfill_start_date = ""
        cached = DiscourseAi::Translation::Progress.refresh

        queries =
          track_sql_queries { get "/admin/plugins/discourse-ai/ai-translations/progress.json" }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(cached.deep_stringify_keys)
        expect(Jobs::RefreshAiTranslationProgress.jobs).to be_empty
        expect(queries.grep(/post_localizations|topic_localizations/)).to be_empty
      end
    end

    context "when not logged in as admin" do
      it "returns 404 for anonymous users" do
        get "/admin/plugins/discourse-ai/ai-translations/progress.json"
        expect(response.status).to eq(404)
      end

      it "returns 404 for regular users" do
        sign_in(user)
        get "/admin/plugins/discourse-ai/ai-translations/progress.json"
        expect(response.status).to eq(404)
      end
    end

    context "when plugin is disabled" do
      before do
        sign_in(admin)
        SiteSetting.discourse_ai_enabled = false
      end

      it "returns 404" do
        get "/admin/plugins/discourse-ai/ai-translations/progress.json"
        expect(response.status).to eq(404)
      end
    end

    context "when translation is not fully enabled" do
      before do
        sign_in(admin)
        SiteSetting.discourse_ai_enabled = true
        SiteSetting.ai_translation_enabled = false
        SiteSetting.content_localization_supported_locales = "en|fr"
      end

      it "returns empty progress" do
        get "/admin/plugins/discourse-ai/ai-translations/progress.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq({ "cached_at" => nil, "targets" => [] })
      end
    end
  end

  describe "#progress_detail" do
    context "when logged in as admin" do
      before do
        sign_in(admin)
        Discourse.redis.flushdb
        Discourse.cache.clear
        Jobs::RefreshAiTranslationProgress.jobs.clear
        SiteSetting.discourse_ai_enabled = true
        SiteSetting.ai_translation_enabled = true
        SiteSetting.content_localization_supported_locales = "en|fr"
        SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      end

      it "returns computing status and enqueues a detail refresh job on cold cache without querying" do
        queries =
          track_sql_queries { get "/admin/plugins/discourse-ai/ai-translations/progress/post.json" }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(
          { "status" => "computing", "cached_at" => nil, "target_type" => "post", "locales" => [] },
        )
        expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
        expect(Jobs::RefreshAiTranslationProgress.jobs.first["args"].first["target_type"]).to eq(
          "post",
        )
        expect(queries.grep(/post_localizations/)).to be_empty
      end

      it "returns 404 for an unsupported target" do
        get "/admin/plugins/discourse-ai/ai-translations/progress/user.json"
        expect(response.status).to eq(404)
        expect(Jobs::RefreshAiTranslationProgress.jobs).to be_empty
      end

      it "serves cached details without running progress queries" do
        cached = DiscourseAi::Translation::Progress.refresh("post")

        queries =
          track_sql_queries { get "/admin/plugins/discourse-ai/ai-translations/progress/post.json" }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(cached.deep_stringify_keys)
        expect(Jobs::RefreshAiTranslationProgress.jobs).to be_empty
        expect(queries.grep(/post_localizations/)).to be_empty
      end
    end

    context "when translation is not fully enabled" do
      before do
        sign_in(admin)
        SiteSetting.discourse_ai_enabled = true
        SiteSetting.ai_translation_enabled = false
        SiteSetting.content_localization_supported_locales = "en|fr"
      end

      it "returns an empty detail response" do
        get "/admin/plugins/discourse-ai/ai-translations/progress/post.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(
          { "target_type" => "post", "cached_at" => nil, "locales" => [] },
        )
      end
    end

    context "when not logged in as admin" do
      it "returns 404 for anonymous users" do
        get "/admin/plugins/discourse-ai/ai-translations/progress/post.json"
        expect(response.status).to eq(404)
      end

      it "returns 404 for regular users" do
        sign_in(user)
        get "/admin/plugins/discourse-ai/ai-translations/progress/post.json"
        expect(response.status).to eq(404)
      end
    end
  end
end
