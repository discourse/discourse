# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::SuggestionsController do
  fab!(:category)
  fab!(:tag)
  fab!(:suggest_group, :group)
  fab!(:review_group, :group)
  fab!(:suggester) { Fabricate(:user, groups: [suggest_group]) }
  fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }
  fab!(:topic) { Fabricate(:topic, category: category, tags: [tag]) }
  fab!(:first_post) do
    Fabricate(:post, topic: topic, post_number: 1, raw: "Original content here.\n")
  end

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.suggested_edits_suggest_groups = suggest_group.id.to_s
    SiteSetting.suggested_edits_review_groups = review_group.id.to_s
    SiteSetting.suggested_edits_included_categories = category.id.to_s
  end

  def create_suggestion!(user:, raw: "Suggested content.\n", reason: nil, post: first_post)
    suggestion =
      Fabricate(
        :suggested_edit,
        post: post,
        user: user,
        raw_suggestion: raw,
        base_post_version: post.version,
        reason: reason,
      )

    DiscourseSuggestedEdits::ChangeExtractor
      .call(original_raw: post.raw, new_raw: raw)
      .each { |change| Fabricate(:suggested_edit_change, suggested_edit: suggestion, **change) }

    suggestion
  end

  def review_update(messages)
    messages.find { |message| message.data[:type] == "suggested_edits_changed" }
  end

  def resolved_update(messages)
    messages.find { |message| message.data[:type] == "suggested_edit_resolved" }
  end

  describe "POST /suggested-edits/suggestions" do
    it "requires login" do
      post "/suggested-edits/suggestions.json",
           params: {
             post_id: first_post.id,
             raw: "New content",
           }

      expect(response.status).to eq(403)
    end

    it "creates a suggestion for authorized users" do
      sign_in(suggester)

      messages =
        MessageBus.track_publish("/suggested-edits/topic/#{topic.id}") do
          post "/suggested-edits/suggestions.json",
               params: {
                 post_id: first_post.id,
                 raw: "New content here.\n",
                 reason: "Improved wording",
               }
        end

      expect(response.status).to eq(201)
      json = response.parsed_body
      expect(json.dig("suggested_edit", "raw_suggestion")).to eq("New content here.\n")
      expect(json.dig("suggested_edit", "reason")).to eq("Improved wording")
      expect(json.dig("suggested_edit", "changes").length).to eq(1)

      expect(messages.length).to eq(1)
      expect(review_update(messages).data[:pending_count]).to eq(1)
      expect(review_update(messages).user_ids).to eq([first_post.user_id])
      expect(review_update(messages).group_ids).to match_array(
        [review_group.id, Group::AUTO_GROUPS[:admins]],
      )
      expect(review_update(messages).user_ids).not_to include(suggester.id)
    end

    it "rejects if raw is same as original" do
      sign_in(suggester)

      post "/suggested-edits/suggestions.json",
           params: {
             post_id: first_post.id,
             raw: first_post.raw,
           }

      expect(response.status).to eq(400)
    end

    it "returns a conflict when the post changed since the suggestion was started" do
      sign_in(suggester)

      expect {
        post "/suggested-edits/suggestions.json",
             params: {
               post_id: first_post.id,
               raw: "New content here.",
               original_text: "Outdated content here.",
             }
      }.not_to change { SuggestedEdit.count }

      expect(response.status).to eq(409)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("discourse_suggested_edits.errors.post_changed"),
      )
    end

    it "rejects duplicate pending suggestions" do
      sign_in(suggester)

      create_suggestion!(user: suggester)

      post "/suggested-edits/suggestions.json",
           params: {
             post_id: first_post.id,
             raw: "Another new content.\n",
           }

      expect(response.status).to eq(400)
    end

    it "rejects oversized raw payloads" do
      sign_in(suggester)
      oversized_raw = "a" * (SiteSetting.max_post_length + 1)

      post "/suggested-edits/suggestions.json",
           params: {
             post_id: first_post.id,
             raw: oversized_raw,
           }

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to include(
        "Raw #{
          I18n.t(
            "errors.messages.too_long_validation",
            count: SiteSetting.max_post_length,
            length: oversized_raw.length,
          )
        }",
      )
    end
  end

  describe "create and revise rate limits" do
    before do
      RateLimiter.enable
      SiteSetting.suggested_edits_max_creates_per_minute = 1
      SiteSetting.suggested_edits_max_revisions_per_minute = 1
    end

    after { RateLimiter.disable }

    it "rate limits suggestion creation per user" do
      limited_user = Fabricate(:user, groups: [suggest_group])
      second_topic = Fabricate(:topic, category: category, tags: [tag])
      second_post = Fabricate(:post, topic: second_topic, post_number: 1, raw: "Second post.\n")

      sign_in(limited_user)

      post "/suggested-edits/suggestions.json",
           params: {
             post_id: first_post.id,
             raw: "First suggestion.\n",
           }
      expect(response.status).to eq(201)

      post "/suggested-edits/suggestions.json",
           params: {
             post_id: second_post.id,
             raw: "Second suggestion.\n",
           }

      expect(response.status).to eq(429)
      expect(response.headers["Retry-After"]).to be_present
    end

    it "rate limits suggestion revisions per user" do
      limited_user = Fabricate(:user, groups: [suggest_group])
      suggestion = create_suggestion!(user: limited_user)

      sign_in(limited_user)

      put "/suggested-edits/suggestions/#{suggestion.id}.json", params: { raw: "First revision.\n" }
      expect(response.status).to eq(200)

      put "/suggested-edits/suggestions/#{suggestion.id}.json",
          params: {
            raw: "Second revision.\n",
          }

      expect(response.status).to eq(429)
      expect(response.headers["Retry-After"]).to be_present
    end
  end

  describe "PUT /suggested-edits/suggestions/:id" do
    fab!(:suggestion) { create_suggestion!(user: suggester) }

    it "allows the suggester to revise" do
      sign_in(suggester)

      put "/suggested-edits/suggestions/#{suggestion.id}.json",
          params: {
            raw: "Revised content.\n",
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("suggested_edit", "raw_suggestion")).to eq(
        "Revised content.\n",
      )
    end

    it "rejects other users and hides suggestions on posts the user cannot see" do
      sign_in(reviewer)
      put "/suggested-edits/suggestions/#{suggestion.id}.json", params: { raw: "Hijacked text." }
      expect(response.status).to eq(403)

      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
      sign_in(suggester)
      put "/suggested-edits/suggestions/#{suggestion.id}.json", params: { raw: "Updated text." }
      expect(response.status).to eq(404)
    end

    it "rejects overlong reasons" do
      sign_in(suggester)

      put "/suggested-edits/suggestions/#{suggestion.id}.json",
          params: {
            raw: "Revised content.\n",
            reason: "a" * 1001,
          }

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"].first).to include("too long")
    end
  end

  describe "DELETE /suggested-edits/suggestions/:id" do
    fab!(:suggestion) { create_suggestion!(user: suggester) }

    it "withdraws only a pending suggestion of the user" do
      sign_in(reviewer)
      delete "/suggested-edits/suggestions/#{suggestion.id}.json"
      expect(response.status).to eq(403)

      sign_in(suggester)
      delete "/suggested-edits/suggestions/0.json"
      expect(response.status).to eq(404)

      delete "/suggested-edits/suggestions/#{suggestion.id}.json"
      expect(response.status).to eq(204)
      expect(suggestion.reload).to be_withdrawn

      delete "/suggested-edits/suggestions/#{suggestion.id}.json"
      expect(response.status).to eq(409)
    end
  end

  describe "GET /suggested-edits/suggestions" do
    fab!(:suggestion) { create_suggestion!(user: suggester) }

    it "lists pending suggestions for reviewers without the full documents" do
      sign_in(reviewer)

      get "/suggested-edits/suggestions.json", params: { post_id: first_post.id }

      expect(response.status).to eq(200)
      listed = response.parsed_body.fetch("suggested_edits").sole
      expect(listed["id"]).to eq(suggestion.id)
      expect(listed.keys).not_to include("rendered_preview", "raw_suggestion")
    end

    it "does not run more queries for suggestions with more changes" do
      first_post.update_columns(raw: (1..10).map { |number| "Line #{number}\n" }.join)
      suggestion.update!(user: first_post.user)
      small = create_suggestion!(user: suggester, raw: first_post.raw.sub("Line 1\n", "Changed\n"))
      sign_in(reviewer)
      list = -> { get "/suggested-edits/suggestions.json", params: { post_id: first_post.id } }
      list.call
      few_changes = track_sql_queries { list.call }.size

      small.update!(raw_suggestion: first_post.raw.gsub(/Line \d*[02468]\n/, "Changed\n"))
      small.replace_changes!
      expect(small.edit_changes.size).to eq(5)

      expect(track_sql_queries { list.call }.size).to eq(few_changes)
    end

    it "hides suggestions from outsiders and on posts the user cannot see" do
      sign_in(Fabricate(:user))
      get "/suggested-edits/suggestions.json", params: { post_id: first_post.id }
      expect(response.parsed_body.fetch("suggested_edits")).to be_empty

      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
      sign_in(reviewer)
      get "/suggested-edits/suggestions.json", params: { post_id: first_post.id }
      expect(response.status).to eq(404)
    end

    it "returns 404 when the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false
      sign_in(reviewer)

      get "/suggested-edits/suggestions.json", params: { post_id: first_post.id }

      expect(response.status).to eq(404)
    end

    it "lists only their own suggestions to suggesters" do
      create_suggestion!(user: Fabricate(:user), raw: "Someone else's content.\n")
      sign_in(suggester)

      get "/suggested-edits/suggestions.json", params: { post_id: first_post.id }

      expect(response.status).to eq(200)
      expect(response.parsed_body.fetch("suggested_edits").map { it["id"] }).to eq([suggestion.id])
      expect(response.parsed_body["remaining_count"]).to eq(0)
    end

    it "lists suggestions in pages" do
      stub_const(described_class, "MAX_LISTED_SUGGESTIONS", 1) do
        latest = create_suggestion!(user: Fabricate(:user))
        sign_in(reviewer)

        get "/suggested-edits/suggestions.json", params: { post_id: first_post.id }
        expect(response.parsed_body["suggested_edits"].map { it["id"] }).to eq([suggestion.id])
        expect(response.parsed_body["remaining_count"]).to eq(1)

        get "/suggested-edits/suggestions.json",
            params: {
              post_id: first_post.id,
              after_id: suggestion.id,
            }
        expect(response.parsed_body["suggested_edits"].map { it["id"] }).to eq([latest.id])
        expect(response.parsed_body["remaining_count"]).to eq(0)
      end
    end
  end

  describe "GET /suggested-edits/suggestions/:id" do
    fab!(:suggestion) { create_suggestion!(user: suggester) }

    it "returns the suggestion for reviewers" do
      sign_in(reviewer)

      get "/suggested-edits/suggestions/#{suggestion.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("suggested_edit", "id")).to eq(suggestion.id)
      expect(response.parsed_body.dig("suggested_edit", "changes")).to be_present
      expect(response.parsed_body["suggested_edit"]).not_to have_key("rendered_preview")
    end

    it "returns the suggestion for the suggester" do
      sign_in(suggester)

      get "/suggested-edits/suggestions/#{suggestion.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("suggested_edit", "raw_suggestion")).to eq(
        suggestion.raw_suggestion,
      )
    end

    it "no longer sends the text of a resolved suggestion, which quotes the old post" do
      sign_in(reviewer)

      %i[stale applied dismissed withdrawn].each do |status|
        suggestion.update!(status:)
        get "/suggested-edits/suggestions/#{suggestion.id}.json"

        expect(response.parsed_body["suggested_edit"]).to include("status" => status.to_s)
        expect(response.parsed_body["suggested_edit"]).not_to include("raw_suggestion", "changes")
      end
    end

    it "rejects outsiders and hides suggestions on posts the user cannot see" do
      sign_in(Fabricate(:user))
      get "/suggested-edits/suggestions/#{suggestion.id}.json"
      expect(response.status).to eq(403)

      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
      sign_in(suggester)
      get "/suggested-edits/suggestions/#{suggestion.id}.json"
      expect(response.status).to eq(404)
    end

    it "includes the rendered preview for reviewers who request it" do
      sign_in(reviewer)

      get "/suggested-edits/suggestions/#{suggestion.id}.json",
          params: {
            include_rendered_preview: true,
          }

      expect(response.status).to eq(200)
      preview = response.parsed_body.dig("suggested_edit", "rendered_preview")
      expect(preview["available"]).to eq(true)
      expect(preview.keys).to contain_exactly("available", "changes", "gaps", "full_post")
      expect(preview["changes"].map { |change| change["id"] }).to eq(
        suggestion.edit_changes.pluck(:id),
      )
      change = preview["changes"].sole
      expect(change["available"]).to eq(true)
      expect(change["inline"]).to include("inline-diff")
      expect(change["side_by_side"]).to include("revision-content --current")
      expect(change.keys).to contain_exactly("id", "available", "inline", "side_by_side")
    end
  end

  describe "rendered preview rate limiting" do
    fab!(:suggestion) { create_suggestion!(user: suggester) }

    before { RateLimiter.enable }
    after { RateLimiter.disable }

    it "rate limits preview renders per reviewer" do
      preview_reviewer = Fabricate(:user, groups: [review_group])
      sign_in(preview_reviewer)

      stub_const(described_class, :RENDERED_PREVIEW_MAX_PER_MINUTE, 1) do
        get "/suggested-edits/suggestions/#{suggestion.id}.json",
            params: {
              include_rendered_preview: true,
            }
        expect(response.status).to eq(200)

        get "/suggested-edits/suggestions/#{suggestion.id}.json",
            params: {
              include_rendered_preview: true,
            }

        expect(response.status).to eq(429)
        expect(response.headers["Retry-After"]).to be_present
      end
    end

    it "does not rate limit show requests without a rendered preview" do
      preview_reviewer = Fabricate(:user, groups: [review_group])
      sign_in(preview_reviewer)

      stub_const(described_class, :RENDERED_PREVIEW_MAX_PER_MINUTE, 1) do
        2.times do
          get "/suggested-edits/suggestions/#{suggestion.id}.json"
          expect(response.status).to eq(200)
        end
      end
    end

    it "does not rate limit preview requests from users who cannot review" do
      sign_in(suggester)

      stub_const(described_class, :RENDERED_PREVIEW_MAX_PER_MINUTE, 1) do
        2.times do
          get "/suggested-edits/suggestions/#{suggestion.id}.json",
              params: {
                include_rendered_preview: true,
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["suggested_edit"]).not_to have_key("rendered_preview")
        end
      end
    end
  end

  describe "PUT /suggested-edits/suggestions/:id/apply" do
    fab!(:suggestion) { create_suggestion!(user: suggester, raw: "New content here.\n") }

    it "applies accepted changes and attributes the edit to the suggester" do
      sign_in(reviewer)
      change_ids = suggestion.edit_changes.pluck(:id)

      messages =
        MessageBus.track_publish("/suggested-edits/topic/#{topic.id}") do
          put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
              params: {
                accepted_change_ids: change_ids,
              }
        end

      expect(response.status).to eq(204)
      expect(suggestion.reload).to be_applied
      expect(first_post.reload.raw).to eq("New content here.")
      expect(first_post.last_editor_id).to eq(suggester.id)
      expect(messages.length).to eq(2)
      expect(review_update(messages).data[:pending_count]).to eq(0)
      expect(review_update(messages).user_ids).to eq([first_post.user_id])
      expect(review_update(messages).group_ids).to match_array(
        [review_group.id, Group::AUTO_GROUPS[:admins]],
      )
      expect(resolved_update(messages).user_ids).to eq([suggester.id])
      expect(resolved_update(messages).group_ids).to be_nil
    end

    it "rejects apply when no changes are selected" do
      sign_in(reviewer)

      put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
          params: {
            accepted_change_ids: [],
          }

      expect(response.status).to eq(400)
    end

    it "rejects apply when the suggestion is stale" do
      suggestion.post.update_column(:version, suggestion.post.version + 1)
      sign_in(reviewer)

      put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
          params: {
            accepted_change_ids: suggestion.edit_changes.pluck(:id),
          }

      expect(response.status).to eq(409)
      expect(suggestion.reload).to be_stale
    end

    it "rejects apply when the suggestion is no longer pending" do
      suggestion.update!(status: :dismissed)
      sign_in(reviewer)

      put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
          params: {
            accepted_change_ids: suggestion.edit_changes.pluck(:id),
          }

      expect(response.status).to eq(409)
    end

    it "applies with change_overrides replacing the after_text" do
      sign_in(reviewer)
      change = suggestion.edit_changes.first

      put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
          params: {
            accepted_change_ids: [change.id],
            change_overrides: {
              change.id.to_s => "Custom reviewer text.\n",
            },
          }

      expect(response.status).to eq(204)
      expect(first_post.reload.raw).to eq("Custom reviewer text.")
    end

    it "rejects change_overrides that are not text" do
      sign_in(reviewer)
      change = suggestion.edit_changes.first

      expect {
        put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
            params: {
              accepted_change_ids: [change.id],
              change_overrides: {
                change.id.to_s => nil,
              },
            },
            as: :json
      }.not_to change { first_post.reload.raw }
      expect(response.status).to eq(400)
    end

    it "does not let an author who cannot edit the post reword a change" do
      SiteSetting.post_edit_time_limit = 1
      first_post.update_columns(created_at: 1.day.ago)
      sign_in(first_post.user)
      change = suggestion.edit_changes.first

      get "/suggested-edits/suggestions/#{suggestion.id}.json"
      expect(response.parsed_body.dig("suggested_edit", "can_reword")).to eq(false)

      expect {
        put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
            params: {
              accepted_change_ids: [change.id],
              change_overrides: {
                change.id.to_s => "Custom author text.",
              },
            }
      }.not_to change { first_post.reload.raw }
      expect(response.status).to eq(403)
    end

    it "does not let users who cannot review apply" do
      sign_in(suggester)

      put "/suggested-edits/suggestions/#{suggestion.id}/apply.json",
          params: {
            accepted_change_ids: suggestion.edit_changes.pluck(:id),
          }

      expect(response.status).to eq(403)
      expect(suggestion.reload).to be_pending
    end
  end

  describe "PUT /suggested-edits/suggestions/:id/dismiss" do
    fab!(:suggestion) { create_suggestion!(user: suggester) }

    it "lets only reviewers dismiss an unresolved suggestion" do
      sign_in(suggester)
      put "/suggested-edits/suggestions/#{suggestion.id}/dismiss.json"
      expect(response.status).to eq(403)

      sign_in(reviewer)
      put "/suggested-edits/suggestions/0/dismiss.json"
      expect(response.status).to eq(404)

      put "/suggested-edits/suggestions/#{suggestion.id}/dismiss.json"
      expect(response.status).to eq(204)
      expect(suggestion.reload).to be_dismissed

      put "/suggested-edits/suggestions/#{suggestion.id}/dismiss.json"
      expect(response.status).to eq(409)
    end
  end
end
