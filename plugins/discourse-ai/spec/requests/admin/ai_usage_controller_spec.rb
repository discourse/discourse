# frozen_string_literal: true

RSpec.describe DiscourseAi::Admin::AiUsageController do
  fab!(:admin)
  fab!(:user)
  fab!(:llm_model)
  let(:usage_report_path) { "/admin/plugins/discourse-ai/ai-usage-report.json" }

  before { enable_current_plugin }

  context "when logged in as admin" do
    before { sign_in(admin) }

    describe "#show" do
      fab!(:log1) do
        AiApiRequestStat.create!(
          provider_id: 1,
          feature_name: "summarize",
          language_model: "gpt-4",
          request_tokens: 100,
          response_tokens: 50,
          created_at: 1.day.ago,
        )
      end

      fab!(:log2) do
        AiApiRequestStat.create!(
          provider_id: 1,
          feature_name: "translate",
          language_model: "gpt-3.5",
          request_tokens: 200,
          response_tokens: 100,
          created_at: 2.days.ago,
        )
      end

      fab!(:log3) do
        AiApiRequestStat.create!(
          provider_id: 1,
          feature_name: "ai_helper",
          language_model: llm_model.name,
          llm_id: llm_model.id,
          request_tokens: 300,
          response_tokens: 150,
          cache_read_tokens: 50,
          created_at: 3.days.ago,
        )
      end

      it "includes a workflow breakdown only for attributed requests in the selected range" do
        workflow = Fabricate(:discourse_workflows_workflow, created_by: admin, name: "Summary demo")
        other_workflow =
          Fabricate(:discourse_workflows_workflow, created_by: admin, name: "Rewrite demo")
        Fabricate(
          :ai_api_audit_log,
          feature_name: "workflow",
          feature_context: {
            workflow_id: workflow.id.to_s,
          },
          llm_model: llm_model,
          request_tokens: 100,
          response_tokens: 30,
          cache_read_tokens: 10,
          estimated_cost: 0.0123,
        )
        Fabricate(
          :ai_api_audit_log,
          feature_name: "workflow",
          feature_context: {
            workflow_id: other_workflow.id.to_s,
          },
          llm_model: llm_model,
          request_tokens: 50,
          response_tokens: 20,
          estimated_cost: 0.002,
        )
        Fabricate(
          :ai_api_audit_log,
          feature_name: "workflow",
          feature_context: {
            workflow_id: workflow.id.to_s,
          },
          created_at: 40.days.ago,
        )
        Fabricate(
          :ai_api_audit_log,
          feature_name: "ai_bot",
          feature_context: {
            workflow_id: workflow.id.to_s,
          },
        )

        get usage_report_path

        expect(response.parsed_body["workflows"]).to match_array(
          [
            {
              "id" => workflow.id,
              "name" => workflow.name,
              "requests" => 1,
              "tokens" => 140,
              "estimated_cost" => 0.0123,
            },
            {
              "id" => other_workflow.id,
              "name" => other_workflow.name,
              "requests" => 1,
              "tokens" => 70,
              "estimated_cost" => 0.002,
            },
          ],
        )

        get usage_report_path, params: { feature: "ai_bot" }
        expect(response.parsed_body["workflows"]).to eq([])

        get usage_report_path,
            params: {
              feature: "workflow",
              model: llm_model.id,
              start_date: 1.day.ago.to_date.to_s,
            }
        expect(response.parsed_body["workflows"].pluck("id")).to match_array(
          [workflow.id, other_workflow.id],
        )

        get usage_report_path, params: { model: 999_999 }
        expect(response.parsed_body["workflows"]).to eq([])

        get usage_report_path,
            params: {
              start_date: 50.days.ago.to_date.to_s,
              end_date: 35.days.ago.to_date.to_s,
            }
        expect(response.parsed_body["workflows"].pluck("id")).to eq([workflow.id])
      end

      it "includes attributed compression while respecting the selected feature" do
        workflow = Fabricate(:discourse_workflows_workflow, created_by: admin)
        Fabricate(
          :ai_api_audit_log,
          feature_name: "context_compression",
          feature_context: {
            workflow_id: workflow.id.to_s,
          },
          request_tokens: 40,
          response_tokens: 10,
        )

        get usage_report_path
        expect(response.parsed_body["workflows"]).to include(
          hash_including("id" => workflow.id, "requests" => 1, "tokens" => 50),
        )

        get usage_report_path, params: { feature: "workflow" }
        expect(response.parsed_body["workflows"]).to eq([])

        get usage_report_path, params: { feature: "context_compression" }
        expect(response.parsed_body["workflows"]).to include(
          hash_including("id" => workflow.id, "requests" => 1, "tokens" => 50),
        )
      end

      it "returns correct data structure" do
        get usage_report_path

        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json).to have_key("data")
        expect(json).to have_key("features")
        expect(json).to have_key("models")
        expect(json).to have_key("summary")
        expect(json["workflows"]).to eq([])
      end

      it "reports rolled-up token totals exceeding the 32-bit integer range" do
        AiApiRequestStat.delete_all
        AiApiRequestStat.create!(
          provider_id: 1,
          feature_name: "ai_bot",
          language_model: llm_model.name,
          llm_id: llm_model.id,
          user_id: user.id,
          request_tokens: 1_500_000_000,
          response_tokens: 100,
          cache_read_tokens: 800_000_000,
          cache_write_tokens: 50,
          rolled_up: true,
          created_at: 1.day.ago,
        )

        get usage_report_path

        expect(response.status).to eq(200)
        expect(response.parsed_body["summary"]["total_tokens"]).to eq(2_300_000_150)
      end

      it "respects date filters" do
        get usage_report_path,
            params: {
              start_date: 3.days.ago.to_date,
              end_date: 1.day.ago.to_date,
            }

        json = response.parsed_body
        expect(json["summary"]["total_tokens"]).to eq(950) # sum of all tokens
      end

      it "respects exact datetime filters" do
        AiApiRequestStat.delete_all

        freeze_time Time.zone.parse("2026-06-15 14:30:00 UTC") do
          AiApiRequestStat.create!(
            provider_id: 1,
            feature_name: "summarize",
            language_model: "gpt-4",
            request_tokens: 1_000_000,
            response_tokens: 500_000,
            created_at: 25.hours.ago,
          )

          AiApiRequestStat.create!(
            provider_id: 1,
            feature_name: "summarize",
            language_model: "gpt-4",
            request_tokens: 100,
            response_tokens: 50,
            created_at: 23.hours.ago,
          )

          get usage_report_path,
              params: {
                start_date: 24.hours.ago.iso8601,
                end_date: Time.current.iso8601,
                timezone: "UTC",
              }
        end

        json = response.parsed_body
        expect(json["summary"]["total_requests"]).to eq(1)
        expect(json["summary"]["total_tokens"]).to eq(150)
      end

      it "filters by feature" do
        get usage_report_path, params: { feature: "summarize" }

        json = response.parsed_body

        features = json["features"]
        expect(features.length).to eq(1)
        expect(features.first["feature_name"]).to eq("summarize")
        expect(features.first["total_tokens"]).to eq(150)
      end

      it "filters by model" do
        get usage_report_path, params: { model: "gpt-3.5" }

        json = response.parsed_body
        models = json["models"]
        expect(models.length).to eq(1)
        expect(models.first["llm"]).to eq("gpt-3.5")
        expect(models.first["total_tokens"]).to eq(300)
      end

      it "shows an estimated cost" do
        get usage_report_path, params: { model: llm_model.name }

        json = response.parsed_body
        summary = json["summary"]
        feature = json["features"].find { |f| f["feature_name"] == "ai_helper" }

        expected_input_spending = llm_model.input_cost * log3.request_tokens / 1_000_000.0
        expected_cached_input_spending =
          llm_model.cached_input_cost * log3.cache_read_tokens / 1_000_000.0
        expected_output_spending = llm_model.output_cost * log3.response_tokens / 1_000_000.0
        expected_total_spending =
          expected_input_spending + expected_cached_input_spending + expected_output_spending

        expect(feature["input_spending"].to_s).to eq(expected_input_spending.to_s)
        expect(feature["output_spending"].to_s).to eq(expected_output_spending.to_s)
        expect(feature["cache_read_spending"].to_s).to eq(expected_cached_input_spending.to_s)
        expect(summary["total_spending"].to_s).to eq(expected_total_spending.round(2).to_s)
      end

      it "includes cache_read_tokens and cache_write_tokens in response" do
        log_with_cache =
          AiApiRequestStat.create!(
            provider_id: 1,
            feature_name: "ai_bot",
            language_model: llm_model.name,
            llm_id: llm_model.id,
            request_tokens: 500,
            response_tokens: 250,
            cache_read_tokens: 100,
            cache_write_tokens: 200,
            created_at: 1.day.ago,
          )

        get usage_report_path

        json = response.parsed_body

        expect(json["summary"]["total_cache_read_tokens"]).to eq(150)
        expect(json["summary"]["total_cache_write_tokens"]).to eq(200)

        ai_bot_feature = json["features"].find { |f| f["feature_name"] == "ai_bot" }
        expect(ai_bot_feature["total_cache_read_tokens"]).to eq(100)
        expect(ai_bot_feature["total_cache_write_tokens"]).to eq(200)

        model_data = json["models"].find { |m| m["llm"] == llm_model.display_name }
        expect(model_data["total_cache_read_tokens"]).to eq(150)
        expect(model_data["total_cache_write_tokens"]).to eq(200)

        period_with_cache_data = json["data"].find { |d| d["total_cache_read_tokens"] > 0 }
        expect(period_with_cache_data["total_cache_read_tokens"]).to be > 0

        expected_cache_read_spending =
          llm_model.cached_input_cost *
            (log3.cache_read_tokens + log_with_cache.cache_read_tokens) / 1_000_000.0
        expected_cache_write_spending =
          llm_model.cache_write_cost * log_with_cache.cache_write_tokens / 1_000_000.0

        expect(model_data["cache_read_spending"].to_s).to eq(expected_cache_read_spending.to_s)
        expect(model_data["cache_write_spending"].to_s).to eq(expected_cache_write_spending.to_s)
      end

      it "handles different period groupings" do
        get usage_report_path, params: { period: "hour" }
        expect(response.status).to eq(200)

        get usage_report_path, params: { period: "month" }
        expect(response.status).to eq(200)
      end
    end

    # spec/requests/admin/ai_usage_controller_spec.rb
    context "with hourly data" do
      before do
        freeze_time Time.parse("2021-02-01 00:00:00")
        # Create data points across different hours
        [23.hours.ago, 22.hours.ago, 21.hours.ago, 20.hours.ago].each do |time|
          AiApiRequestStat.create!(
            provider_id: 1,
            feature_name: "summarize",
            language_model: "gpt-4",
            request_tokens: 100,
            response_tokens: 50,
            created_at: time,
          )
        end
      end

      it "returns hourly data when period is day" do
        get usage_report_path,
            params: {
              start_date: 1.day.ago.to_date,
              end_date: Time.current.to_date,
            }

        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json["data"].length).to eq(4)

        data_by_hour = json["data"].index_by { |d| Time.parse(d["period"]).hour }

        expect(data_by_hour.keys.length).to eq(4)
        expect(data_by_hour.first[1]["total_tokens"]).to eq(150)
      end
    end

    context "with different timezones" do
      before { freeze_time Time.parse("2024-07-28 00:30:00 UTC") }

      let(:base_time) { Time.parse("2024-07-28 00:30:00 UTC") } # 8:30 AM Singapore
      let(:singapore_tz) { "Asia/Singapore" }

      let!(:log_sg1) do
        AiApiRequestStat.create!(
          provider_id: 1,
          feature_name: "summarize",
          language_model: "gpt-4",
          request_tokens: 1000,
          response_tokens: 50,
          created_at: base_time,
        )
      end

      let!(:log_sg2) do
        AiApiRequestStat.create!(
          provider_id: 1,
          feature_name: "summarize",
          language_model: "gpt-4",
          request_tokens: 1000,
          response_tokens: 50,
          created_at: base_time - 1.hour,
        )
      end

      it "shows correct data across timezone boundaries" do
        report =
          DiscourseAi::Completions::Report.new(
            start_date: base_time.in_time_zone(singapore_tz).beginning_of_day,
            end_date: base_time.in_time_zone(singapore_tz).end_of_day,
            timezone: singapore_tz,
          )

        expect(report.tokens_by_period(:hour).count).to eq(2)
      end
    end

    # parity: plugin-ai.usage.utc-days
    it "returns today's daily bucket in UTC for users west of UTC" do
      freeze_time Time.utc(2026, 12, 29, 18, 0, 0) do
        AiApiRequestStat.create!(
          provider_id: 1,
          feature_name: "summarize",
          language_model: "gpt-4",
          request_tokens: 100,
          response_tokens: 50,
          created_at: Time.current,
        )

        get usage_report_path,
            params: {
              start_date: 7.days.ago.iso8601,
              end_date: Time.current.iso8601,
              timezone: "America/New_York",
            }
      end

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["period"]).to eq("day")
      expect(json["data"].last["period"]).to start_with("2026-12-29T00:00:00")
    end
  end

  context "when not admin" do
    before { sign_in(user) }

    it "blocks access" do
      get usage_report_path
      expect(response.status).to eq(404)
    end
  end

  context "when plugin disabled" do
    before do
      SiteSetting.discourse_ai_enabled = false
      sign_in(admin)
    end

    it "returns error" do
      get usage_report_path
      expect(response.status).to eq(404)
    end
  end
end
