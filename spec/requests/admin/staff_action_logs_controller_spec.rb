# frozen_string_literal: true

RSpec.describe Admin::StaffActionLogsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  describe "#index" do
    shared_examples "staff action logs accessible" do
      # parity: logs.staff-actions.access.staff
      it "returns logs" do
        topic = Fabricate(:topic)
        StaffActionLogger.new(Discourse.system_user).log_topic_delete_recover(topic, "delete_topic")

        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:delete_topic],
            }

        json = response.parsed_body
        expect(response.status).to eq(200)

        expect(json["staff_action_logs"].length).to eq(1)
        expect(json["staff_action_logs"][0]["action_name"]).to eq("delete_topic")

        expect(json["extras"]["user_history_actions"]).to include(
          "id" => "delete_topic",
          "action_id" => UserHistory.actions[:delete_topic],
        )
      end

      describe "filter logs by date" do
        before do
          freeze_time
          topic = Fabricate(:topic)
          StaffActionLogger.new(Discourse.system_user).log_topic_delete_recover(
            topic,
            "delete_topic",
          )
          freeze_time 3.days.from_now
          StaffActionLogger.new(Discourse.system_user).log_silence_user(user, details: "test")
          freeze_time 2.days.from_now
          StaffActionLogger.new(Discourse.system_user).log_user_suspend(user, "reason")
        end

        it "filter logs by start_date" do
          get "/admin/logs/staff_action_logs.json", params: { start_date: 3.days.ago.iso8601 }

          json = response.parsed_body
          expect(response.status).to eq(200)

          expect(json["staff_action_logs"].length).to eq(2)
          expect(json["staff_action_logs"][0]["action_name"]).to eq("suspend_user")
          expect(json["staff_action_logs"][1]["action_name"]).to eq("silence_user")
        end

        it "filter logs by end_date" do
          get "/admin/logs/staff_action_logs.json", params: { end_date: 1.day.ago.iso8601 }

          json = response.parsed_body
          expect(response.status).to eq(200)

          expect(json["staff_action_logs"].length).to eq(2)
          expect(json["staff_action_logs"][0]["action_name"]).to eq("silence_user")
          expect(json["staff_action_logs"][1]["action_name"]).to eq("delete_topic")
        end

        it "filter logs by start_date and end_date" do
          get "/admin/logs/staff_action_logs.json",
              params: {
                start_date: 3.days.ago.iso8601,
                end_date: 1.day.ago.iso8601,
              }

          json = response.parsed_body
          expect(response.status).to eq(200)

          expect(json["staff_action_logs"].length).to eq(1)
          expect(json["staff_action_logs"][0]["action_name"]).to eq("silence_user")
        end

        it "keeps the search and the dates when loading more" do
          filters = { search: user.username, start_date: 3.days.ago.iso8601 }
          get "/admin/logs/staff_action_logs.json", params: filters

          load_more = response.parsed_body["load_more_staff_action_logs"]
          expect(Rack::Utils.parse_query(URI(load_more).query)).to include(filters.stringify_keys)
        end
      end

      describe "when limit params is invalid" do
        include_examples "invalid limit params",
                         "/admin/logs/staff_action_logs.json",
                         described_class::INDEX_LIMIT
      end
    end

    context "when logged in as an admin" do
      before do
        admin.update!(last_seen_at: 1.day.ago)
        sign_in(admin)
      end

      include_examples "staff action logs accessible"

      it "shows the matched IP in same-IP deletion contexts alongside the last-seen IP" do
        matched_ip = "42.42.42.42"
        last_seen_ip = "198.51.100.7"
        target_user = Fabricate(:user, registration_ip_address: matched_ip)
        Fabricate(:user, ip_address: last_seen_ip, registration_ip_address: matched_ip)

        delete "/admin/users/delete-others-with-same-ip.json",
               params: {
                 user_id: target_user.id,
                 ip_type: "registration",
               }
        expect(response.status).to eq(200)

        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:delete_user],
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["staff_action_logs"].first).to include(
          "ip_address" => last_seen_ip,
          "context" => I18n.t("user.destroy_reasons.same_ip_address", ip_address: matched_ip),
        )
      end

      it "filters bot creation as a native staff action" do
        bot = Fabricate(:user, id: -1234)
        creation = StaffActionLogger.new(admin).log_bot_creation(bot)
        StaffActionLogger.new(admin).log_site_setting_change("title", "old", "new")

        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:create_bot],
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["staff_action_logs"]).to contain_exactly(
          include("id" => creation.id, "action_name" => "create_bot"),
        )
        expect(response.parsed_body["extras"]["user_history_actions"]).to include(
          "id" => "create_bot",
          "action_id" => UserHistory.actions[:create_bot],
        )
      end

      it "retains stored full names for administrators when names are disabled" do
        SiteSetting.enable_names = false
        user.update!(name: "Current Private Name")
        StaffActionLogger.new(admin).log_user_deletion(user)
        StaffActionLogger.new(admin).log_name_change(
          user.id,
          "Previous Private Name",
          "New Private Name",
        )

        get "/admin/logs/staff_action_logs.json"

        expect(response.status).to eq(200)
        logs_by_action =
          response.parsed_body["staff_action_logs"].index_by { |log| log["action_name"] }
        expect(logs_by_action["delete_user"]["details"]).to include(user.name)
        expect(logs_by_action["change_name"]).to include(
          "previous_value" => "Previous Private Name",
          "new_value" => "New Private Name",
        )
      end

      it "generates logs with pages" do
        4.times do |idx|
          StaffActionLogger.new(Discourse.system_user).log_site_setting_change(
            "title",
            "value #{idx}",
            "value #{idx + 1}",
          )
        end

        get "/admin/logs/staff_action_logs.json", params: { limit: 3 }
        expect(response.parsed_body["staff_action_logs"].length).to eq(3)
        expect(response.parsed_body["staff_action_logs"][0]["new_value"]).to eq("value 4")

        get "/admin/logs/staff_action_logs.json", params: { limit: 3, page: 1 }
        expect(response.parsed_body["staff_action_logs"].length).to eq(1)
        expect(response.parsed_body["staff_action_logs"][0]["new_value"]).to eq("value 1")
      end

      # parity: logs.staff-actions.admin-only-actions
      it "sees admin-only actions" do
        StaffActionLogger.new(admin).log_site_setting_change("title", "old", "new")

        get "/admin/logs/staff_action_logs.json"

        expect(response.parsed_body["staff_action_logs"].map { |l| l["action_name"] }).to include(
          "change_site_setting",
        )
      end

      it "sees full content for private topics" do
        pm = Fabricate(:private_message_topic)
        StaffActionLogger.new(admin).log_topic_delete_recover(pm, "delete_topic")

        get "/admin/logs/staff_action_logs.json"

        expect(response.parsed_body["staff_action_logs"].first["details"]).to include(pm.title)
      end

      describe "reviewable_id" do
        it "is included when the staff action log is linked to a reviewable" do
          reviewable = Fabricate(:reviewable_queued_post_topic)
          UserHistory.create!(
            action: UserHistory.actions[:post_approved],
            acting_user_id: admin.id,
            reviewable_id: reviewable.id,
          )

          get "/admin/logs/staff_action_logs.json",
              params: {
                action_id: UserHistory.actions[:post_approved],
              }

          expect(response.parsed_body["staff_action_logs"].first["reviewable_id"]).to eq(
            reviewable.id,
          )
        end

        it "is omitted when the staff action log has no reviewable" do
          StaffActionLogger.new(admin).log_site_setting_change("title", "old", "new")

          get "/admin/logs/staff_action_logs.json",
              params: {
                action_id: UserHistory.actions[:change_site_setting],
              }

          expect(response.parsed_body["staff_action_logs"].first).not_to have_key("reviewable_id")
        end
      end

      context "when staff actions are extended" do
        let(:plugin_extended_action) { :confirmed_ham }

        before { UserHistory.stubs(:staff_actions).returns([plugin_extended_action]) }
        after { UserHistory.unstub(:staff_actions) }

        it "uses custom_staff id for unknown actions" do
          get "/admin/logs/staff_action_logs.json"

          action = response.parsed_body["extras"]["user_history_actions"].first
          expect(action["id"]).to eq(plugin_extended_action.to_s)
          expect(action["action_id"]).to eq(UserHistory.actions[:custom_staff])
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "staff action logs accessible"

      # parity: logs.staff-actions.moderator-ip-masked
      it "masks the matched IP in same-IP deletion contexts without IP viewing permission" do
        SiteSetting.moderators_view_ips = false
        matched_ip = "42.42.42.42"
        last_seen_ip = "198.51.100.7"
        target_user = Fabricate(:user, registration_ip_address: matched_ip)
        Fabricate(:user, ip_address: last_seen_ip, registration_ip_address: matched_ip)

        sign_in(admin)
        delete "/admin/users/delete-others-with-same-ip.json",
               params: {
                 user_id: target_user.id,
                 ip_type: "registration",
               }
        expect(response.status).to eq(200)

        sign_in(moderator)
        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:delete_user],
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["staff_action_logs"].first).to include(
          "ip_address" => nil,
          "context" =>
            I18n.t(
              "user.destroy_reasons.same_ip_address",
              ip_address: I18n.t("staff_action_logs.redacted"),
            ),
        )
        expect(response.body).not_to include(matched_ip)
        expect(response.body).not_to include(last_seen_ip)
      end

      it "masks IPv6 addresses in same-IP deletion contexts without IP viewing permission" do
        SiteSetting.moderators_view_ips = false
        redacted = I18n.t("staff_action_logs.redacted")
        addresses = %w[2001:db8::1 2001:db8:1234:: ::1]
        addresses.each do |address|
          StaffActionLogger.new(admin).log_user_deletion(
            Fabricate(:user, ip_address: address),
            context: I18n.t("user.destroy_reasons.same_ip_address", ip_address: address),
          )
        end

        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:delete_user],
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["staff_action_logs"].pluck("context")).to all(
          eq(I18n.t("user.destroy_reasons.same_ip_address", ip_address: redacted)),
        )
        addresses.each { |address| expect(response.body).not_to include(address) }
      end

      it "keeps deletion contexts that only contain address-shaped text" do
        SiteSetting.moderators_view_ips = false
        StaffActionLogger.new(admin).log_user_deletion(
          Fabricate(:user),
          context: "Same IP address as keeper",
        )
        StaffActionLogger.new(admin).log_user_deletion(
          Fabricate(:user),
          context: "Deleted while reviewing Jobs::Base failures",
        )
        StaffActionLogger.new(admin).log_user_deletion(
          Fabricate(:user),
          context: "Deleted while reviewing Service::Base failures",
        )

        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:delete_user],
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["staff_action_logs"].pluck("context")).to contain_exactly(
          "Same IP address as keeper",
          "Deleted while reviewing Jobs::Base failures",
          "Deleted while reviewing Service::Base failures",
        )
      end

      it "keeps IP-shaped contexts on actions that never embedded an address" do
        SiteSetting.moderators_view_ips = false
        StaffActionLogger.new(admin).log_username_change(
          user,
          "old username",
          "new username",
          context: "Moved off 203.0.113.9",
        )

        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:change_username],
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["staff_action_logs"].first["context"]).to eq(
          "Moved off 203.0.113.9",
        )
      end

      it "hides stored full names when names are disabled" do
        SiteSetting.enable_names = false
        user.update!(name: "Current Private\nFull Name")
        StaffActionLogger.new(admin).log_user_deletion(user)
        topic = Fabricate(:topic, user: user, title: "Welcome to the community (2026 edition)")
        post =
          Fabricate(
            :post,
            user: user,
            topic: topic,
            raw: "Quoting the old log (below)\ntopic: Forged title",
          )
        StaffActionLogger.new(admin).log_post_deletion(post)
        StaffActionLogger.new(admin).log_topic_delete_recover(topic)
        StaffActionLogger.new(admin).log_name_change(
          user.id,
          "Previous Private Name",
          "New Private Name",
        )

        get "/admin/logs/staff_action_logs.json"

        expect(response.status).to eq(200)
        expect(response.body).not_to include("Previous Private Name", "New Private Name")

        logs_by_action =
          response.parsed_body["staff_action_logs"].index_by { |log| log["action_name"] }
        name_details =
          logs_by_action
            .values_at("delete_user", "delete_post", "delete_topic")
            .pluck("details")
            .join
        expect(name_details).not_to include(*user.name.lines(chomp: true))
        expect(logs_by_action["delete_topic"]["details"]).to include("title: #{topic.title}\n")
        expect(logs_by_action["delete_user"]["details"]).to include("username: #{user.username}")
        expect(logs_by_action["delete_post"]["details"]).to include(
          "user: #{user.username}\ntopic: #{topic.title}\npost_number: #{post.post_number}\n",
        )
        expect(logs_by_action["change_name"]).to include(
          "previous_value" => nil,
          "new_value" => nil,
        )
      end

      it "keeps post content that quotes an author line when the author was deleted" do
        SiteSetting.enable_names = false
        post =
          Fabricate(
            :post,
            raw: "Copied from the log:\nuser: someone (quoted in the post)\nraw: more text",
          )
        post.update_columns(user_id: nil)
        StaffActionLogger.new(admin).log_post_recover(post.reload)

        get "/admin/logs/staff_action_logs.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["staff_action_logs"].sole["details"]).to include(
          "user: (deleted user)\nraw: #{post.raw}",
        )
      end

      it "does not see admin-only actions" do
        StaffActionLogger.new(admin).log_site_setting_change("title", "old", "new")
        StaffActionLogger.new(admin).log_web_hook(
          Fabricate(:web_hook),
          UserHistory.actions[:web_hook_create],
        )
        StaffActionLogger.new(admin).log_api_key(
          Fabricate(:api_key),
          UserHistory.actions[:api_key_create],
        )

        get "/admin/logs/staff_action_logs.json"

        action_names = response.parsed_body["staff_action_logs"].map { |l| l["action_name"] }
        expect(action_names).not_to include(
          "change_site_setting",
          "web_hook_create",
          "api_key_create",
        )
      end

      it "sees full content for public topics" do
        topic = Fabricate(:topic)
        StaffActionLogger.new(admin).log_topic_delete_recover(topic, "delete_topic")

        get "/admin/logs/staff_action_logs.json"

        expect(response.parsed_body["staff_action_logs"].first["details"]).to include(topic.title)
      end

      it "redacts content for private topics" do
        pm = Fabricate(:private_message_topic)
        StaffActionLogger.new(admin).log_topic_delete_recover(pm, "delete_topic")

        get "/admin/logs/staff_action_logs.json"

        log = response.parsed_body["staff_action_logs"].first
        expect(log["details"]).to eq(I18n.t("staff_action_logs.redacted"))
        expect(log["context"]).to be_nil
      end

      it "redacts content for restricted categories" do
        SiteSetting.moderators_manage_categories = true
        category = Fabricate(:private_category, group: Fabricate(:group))
        StaffActionLogger.new(admin).log_category_creation(category)

        get "/admin/logs/staff_action_logs.json"

        expect(response.parsed_body["staff_action_logs"].first["details"]).to eq(
          I18n.t("staff_action_logs.redacted"),
        )
      end

      it "redacts content when referenced topic is deleted" do
        topic = Fabricate(:topic)
        StaffActionLogger.new(admin).log_topic_delete_recover(topic, "delete_topic")
        topic.destroy!

        get "/admin/logs/staff_action_logs.json"

        log = response.parsed_body["staff_action_logs"].first
        expect(log["details"]).to eq(I18n.t("staff_action_logs.redacted"))
        expect(log["context"]).to be_nil
      end

      it "redacts content when referenced post is deleted" do
        post = Fabricate(:post)
        StaffActionLogger.new(admin).log_post_edit(post, old_raw: "old content")
        post.destroy!

        get "/admin/logs/staff_action_logs.json"

        expect(response.parsed_body["staff_action_logs"].first["details"]).to eq(
          I18n.t("staff_action_logs.redacted"),
        )
      end

      it "redacts content when referenced category is deleted" do
        SiteSetting.moderators_manage_categories = true
        category = Fabricate(:category)
        StaffActionLogger.new(admin).log_category_creation(category)
        category.destroy!

        get "/admin/logs/staff_action_logs.json"

        expect(response.parsed_body["staff_action_logs"].first["details"]).to eq(
          I18n.t("staff_action_logs.redacted"),
        )
      end

      it "hides category actions when moderators_manage_categories is disabled" do
        SiteSetting.moderators_manage_categories = false
        category = Fabricate(:category)
        StaffActionLogger.new(admin).log_category_creation(category)

        get "/admin/logs/staff_action_logs.json"

        action_names = response.parsed_body["staff_action_logs"].map { |l| l["action_name"] }
        expect(action_names).not_to include("create_category")
      end

      it "shows category actions when moderators_manage_categories is enabled" do
        SiteSetting.moderators_manage_categories = true
        category = Fabricate(:category)
        StaffActionLogger.new(admin).log_category_creation(category)

        get "/admin/logs/staff_action_logs.json"

        action_names = response.parsed_body["staff_action_logs"].map { |l| l["action_name"] }
        expect(action_names).to include("create_category")
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: logs.staff-actions.access.non-staff
      it "denies access with a 404 response" do
        get "/admin/logs/staff_action_logs.json",
            params: {
              action_id: UserHistory.actions[:delete_topic],
            }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#diff" do
    shared_examples "theme diffs accessible" do
      it "generates diffs for theme changes" do
        theme = Fabricate(:theme)
        theme.set_field(target: :mobile, name: :scss, value: "body {.up}")
        theme.set_field(target: :common, name: :scss, value: "omit-dupe")

        original_json =
          ThemeSerializer.new(theme, root: false, include_theme_field_values: true).to_json

        theme.set_field(target: :mobile, name: :scss, value: "body {.down}")

        record = StaffActionLogger.new(Discourse.system_user).log_theme_change(original_json, theme)

        get "/admin/logs/staff_action_logs/#{record.id}/diff.json"
        expect(response.status).to eq(200)

        parsed = response.parsed_body
        expect(parsed["side_by_side"]).to include("up")
        expect(parsed["side_by_side"]).to include("down")

        expect(parsed["side_by_side"]).not_to include("omit-dupe")
      end
    end

    shared_examples "tag_group diffs accessible" do
      it "generates diffs for tag_group changes" do
        tag1 = Fabricate(:tag)
        tag2 = Fabricate(:tag)
        tag3 = Fabricate(:tag)
        tag_group1 = Fabricate(:tag_group, tags: [tag1, tag2])

        old_json = TagGroupSerializer.new(tag_group1, root: false).to_json

        tag_group2 = Fabricate(:tag_group, tags: [tag2, tag3])

        new_json = TagGroupSerializer.new(tag_group2, root: false).to_json

        record =
          StaffActionLogger.new(Discourse.system_user).log_tag_group_change(
            tag_group2.name,
            old_json,
            new_json,
          )

        get "/admin/logs/staff_action_logs/#{record.id}/diff.json"
        expect(response.status).to eq(200)

        parsed = response.parsed_body

        name_diff = <<-HTML
          <h3>name</h3><p></p><table class="markdown"><tr><td class="--previous"><del>#{tag_group1.name}</del></td><td class="--current"><ins>#{tag_group2.name}</ins></td></tr></table>
        HTML
        expect(parsed["side_by_side"]).to include(name_diff.strip)
        expect(parsed["side_by_side"]).to include("<del>#{tag1.name}</del>")
        expect(parsed["side_by_side"]).to include("<ins>#{tag3.name}</ins>")
      end

      it "generates diffs for old tag_group format with tag_names" do
        tag1 = Fabricate(:tag)
        tag2 = Fabricate(:tag)
        tag3 = Fabricate(:tag)

        old_json = {
          name: "old_group",
          tag_names: [tag1.name, tag2.name],
          parent_tag_name: [],
          one_per_topic: false,
          permissions: {
            "0" => 1,
          },
        }.to_json

        new_json = {
          name: "new_group",
          tag_names: [tag2.name, tag3.name],
          parent_tag_name: [],
          one_per_topic: false,
          permissions: {
            "0" => 1,
          },
        }.to_json

        record =
          StaffActionLogger.new(Discourse.system_user).log_tag_group_change(
            "new_group",
            old_json,
            new_json,
          )

        get "/admin/logs/staff_action_logs/#{record.id}/diff.json"
        expect(response.status).to eq(200)

        parsed = response.parsed_body
        expect(parsed["side_by_side"]).to include("<h3>tag_names</h3>")
        expect(parsed["side_by_side"]).to include("<del>#{tag1.name}</del>")
        expect(parsed["side_by_side"]).to include("<ins>#{tag3.name}</ins>")
      end
    end

    context "when logged in as an admin" do
      before do
        admin.update!(last_seen_at: 1.day.ago)
        sign_in(admin)
      end

      include_examples "theme diffs accessible"
      include_examples "tag_group diffs accessible"

      it "is not erroring when current value is empty" do
        theme = Fabricate(:theme)
        StaffActionLogger.new(admin).log_theme_destroy(theme)
        get "/admin/logs/staff_action_logs/#{UserHistory.last.id}/diff.json"
        expect(response.status).to eq(200)
      end

      it "falls back when diff generation exceeds the comparison budget" do
        theme = Fabricate(:theme)
        theme.set_field(target: :mobile, name: :scss, value: "body {.up}")
        original_json =
          ThemeSerializer.new(theme, root: false, include_theme_field_values: true).to_json
        theme.set_field(target: :mobile, name: :scss, value: "body {.down}")
        record = StaffActionLogger.new(Discourse.system_user).log_theme_change(original_json, theme)

        ONPDiff
          .any_instance
          .stubs(:compose)
          .raises(
            ONPDiff::DiffLimitExceeded.new(
              comparisons_used: 1,
              comparison_budget: 0,
              left_size: 1,
              right_size: 1,
            ),
          )

        get "/admin/logs/staff_action_logs/#{record.id}/diff.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["side_by_side"]).to include(I18n.t("errors.diff_too_complex"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "tag_group diffs accessible"

      it "denies access to theme diffs (admin-only action)" do
        theme = Fabricate(:theme)
        record = StaffActionLogger.new(Discourse.system_user).log_theme_change("{}", theme)

        get "/admin/logs/staff_action_logs/#{record.id}/diff.json"
        expect(response.status).to eq(404)
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "denies access with a 404 response" do
        theme = Fabricate(:theme)
        StaffActionLogger.new(admin).log_theme_destroy(theme)

        get "/admin/logs/staff_action_logs/#{UserHistory.last.id}/diff.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end
end
