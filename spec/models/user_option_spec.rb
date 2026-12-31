# frozen_string_literal: true

RSpec.describe UserOption do
  describe "#ensure_consistency!" do
    it "recreates missing user option records" do
      user = Fabricate(:user)
      user.user_option.destroy
      UserOption.ensure_consistency!

      user.reload

      expect(user.user_option.email_level).to eq(SiteSetting.default_email_level)
      expect(user.user_option.email_messages_level).to eq(SiteSetting.default_email_messages_level)
    end
  end

  describe "defaults" do
    fab!(:user)

    it "redirects to top when a reason exists" do
      user.user_option.expects(:redirected_to_top).returns(reason: "42")
      expect(user.user_option.should_be_redirected_to_top).to eq(true)
    end

    it "does not redirect to top when no reason exists" do
      user.user_option.expects(:redirected_to_top).returns(nil)
      expect(user.user_option.should_be_redirected_to_top).to eq(false)
    end

    it "does not hide profile and presence by default" do
      expect(user.user_option.hide_profile).to eq(false)
      expect(user.user_option.hide_presence).to eq(false)
    end

    it "enables automatic translation without assuming understood languages" do
      expect(user.user_option.automatically_translate).to eq(true)
      expect(user.user_option.understood_languages).to eq([])
    end

    it "sets the digest frequency correctly" do
      SiteSetting.default_email_digest_frequency = 1440
      user = Fabricate(:user)
      expect(user.user_option.email_digests).to eq(true)
      expect(user.user_option.digest_after_minutes).to eq(1440)
    end

    it "sets the disabled digest frequency correctly" do
      SiteSetting.default_email_digest_frequency = 0
      user = Fabricate(:user)
      expect(user.user_option.email_digests).to eq(false)
      expect(user.user_option.digest_after_minutes).to eq(0)
    end

    it "enables sidebar_link_to_filtered_list from its default site setting" do
      SiteSetting.default_sidebar_link_to_filtered_list = true
      user = Fabricate(:user)
      expect(user.user_option.sidebar_link_to_filtered_list).to eq(true)
    end

    it "disables sidebar_link_to_filtered_list from its default site setting" do
      SiteSetting.default_sidebar_link_to_filtered_list = false
      user = Fabricate(:user)
      expect(user.user_option.sidebar_link_to_filtered_list).to eq(false)
    end

    it "enables sidebar_show_count_of_new_items from its default site setting" do
      SiteSetting.default_sidebar_show_count_of_new_items = true
      user = Fabricate(:user)
      expect(user.user_option.sidebar_show_count_of_new_items).to eq(true)
    end

    it "disables sidebar_show_count_of_new_items from its default site setting" do
      SiteSetting.default_sidebar_show_count_of_new_items = false
      user = Fabricate(:user)
      expect(user.user_option.sidebar_show_count_of_new_items).to eq(false)
    end

    it "sets composition_mode from the default site setting" do
      SiteSetting.default_composition_mode = UserOption.composition_mode_types[:markdown]
      user = Fabricate(:user)
      expect(user.user_option.composition_mode).to eq(UserOption.composition_mode_types[:markdown])
    end

    it "preserves explicitly assigned composition_mode and timezone when built before create" do
      SiteSetting.default_composition_mode = UserOption.composition_mode_types[:rich]
      markdown_user =
        Fabricate(
          :user,
          composition_mode: UserOption.composition_mode_types[:markdown],
          timezone: "Europe/Paris",
        )
      expect(markdown_user.user_option.reload.composition_mode).to eq(
        UserOption.composition_mode_types[:markdown],
      )
      expect(markdown_user.user_option.timezone).to eq("Europe/Paris")

      SiteSetting.default_composition_mode = UserOption.composition_mode_types[:markdown]
      rich_user = Fabricate(:user, composition_mode: UserOption.composition_mode_types[:rich])
      expect(rich_user.user_option.reload.composition_mode).to eq(
        UserOption.composition_mode_types[:rich],
      )
    end

    it "skips updating topic_users on create and updates them when auto_track_topics_after_msecs changes" do
      create_queries = track_sql_queries { Fabricate(:user) }
      expect(create_queries.grep(/topic_users/)).to be_empty

      topic_user =
        Fabricate(
          :topic_user,
          user: user,
          notification_level: TopicUser.notification_levels[:regular],
          notifications_reason_id: nil,
          total_msecs_viewed: 5000,
        )

      user.user_option.update!(auto_track_topics_after_msecs: 1000)

      expect(topic_user.reload.notification_level).to eq(TopicUser.notification_levels[:tracking])
    end

    it "updates tracked topics when recreating a missing user_option for an existing user" do
      SiteSetting.default_other_auto_track_topics_after_msecs = 60_000
      existing_user = Fabricate(:user)
      existing_user.user_option.destroy!
      topic_user =
        Fabricate(
          :topic_user,
          user: existing_user,
          notification_level: TopicUser.notification_levels[:regular],
          notifications_reason_id: nil,
          total_msecs_viewed: 120_000,
        )

      UserOption.ensure_consistency!

      expect(topic_user.reload.notification_level).to eq(TopicUser.notification_levels[:tracking])
    end

    it "stores each supported default calendar" do
      %w[ics google outlook apple].each do |calendar|
        user.user_option.update!(default_calendar: calendar)

        expect(user.user_option.reload.default_calendar).to eq(calendar)
      end
    end
  end

  describe "understood languages" do
    fab!(:user)

    it "accepts supported locales" do
      expect(user.user_option.update(understood_languages: %w[en ja])).to eq(true)
    end

    it "rejects unsupported locales" do
      expect(user.user_option.update(understood_languages: ["not-a-locale"])).to eq(false)
      expect(user.user_option.errors[:understood_languages]).to be_present
    end

    it "allows unrelated preferences to be saved after a language provider is removed" do
      user.user_option.update!(understood_languages: ["en"])
      LocaleSiteSetting.stubs(:supported_locales).returns(["ja"])

      expect(user.user_option.update(automatically_translate: false)).to eq(true)
      expect(user.user_option.reload.automatically_translate).to eq(false)
    end
  end

  describe "site settings" do
    it "applies defaults from site settings" do
      SiteSetting.default_other_enable_quoting = false
      SiteSetting.default_other_enable_smart_lists = false
      SiteSetting.default_other_enable_markdown_monospace_font = false
      SiteSetting.default_other_external_links_in_new_tab = true
      SiteSetting.default_other_dynamic_favicon = true
      SiteSetting.default_other_skip_new_user_tips = true
      SiteSetting.default_watched_precedence_over_muted = true

      user = Fabricate(:user)

      expect(user.user_option.enable_quoting).to eq(false)
      expect(user.user_option.enable_smart_lists).to eq(false)
      expect(user.user_option.enable_markdown_monospace_font).to eq(false)
      expect(user.user_option.external_links_in_new_tab).to eq(true)
      expect(user.user_option.dynamic_favicon).to eq(true)
      expect(user.user_option.skip_new_user_tips).to eq(true)
      expect(user.user_option.watched_precedence_over_muted).to eq(true)
    end
  end

  describe "#mailing_list_mode" do
    fab!(:forum_user, :user)
    fab!(:mailing_list_user, :user)

    before do
      forum_user.user_option.update(mailing_list_mode: false)
      mailing_list_user.user_option.update(mailing_list_mode: true)
    end

    it "returns false when mailing-list mode is disabled" do
      SiteSetting.disable_mailing_list_mode = true
      expect(forum_user.user_option.mailing_list_mode).to eq(false)
      expect(mailing_list_user.user_option.mailing_list_mode).to eq(false)
    end

    it "returns the stored value when mailing-list mode is allowed" do
      SiteSetting.disable_mailing_list_mode = false
      expect(forum_user.user_option.mailing_list_mode).to eq(false)
      expect(mailing_list_user.user_option.mailing_list_mode).to eq(true)
    end
  end

  describe ".redirected_to_top" do
    fab!(:user)

    it "has no reason when redirect_users_to_top_page is disabled" do
      SiteSetting.redirect_users_to_top_page = false
      expect(user.user_option.redirected_to_top).to eq(nil)
    end

    context "when `SiteSetting.redirect_users_to_top_page` is enabled" do
      before { SiteSetting.redirect_users_to_top_page = true }

      it "has no reason when top is absent from the top menu" do
        SiteSetting.top_menu = "latest"
        expect(user.user_option.redirected_to_top).to eq(nil)
      end

      context "when top is in the `SiteSetting.top_menu`" do
        before { SiteSetting.top_menu = "latest|top" }

        it "has no reason when there are too few topics" do
          SiteSetting.expects(:min_redirected_to_top_period).returns(nil)
          expect(user.user_option.redirected_to_top).to eq(nil)
        end

        context "when there are enough topics" do
          before { SiteSetting.expects(:min_redirected_to_top_period).returns(:monthly) }

          describe "a new user" do
            before do
              user.stubs(:trust_level).returns(0)
              user.stubs(:last_seen_at).returns(5.minutes.ago)
            end

            after { Discourse.redis.flushdb }

            it "has a reason for the first visit" do
              freeze_time do
                delay = SiteSetting.active_user_rate_limit_secs / 2

                expect_enqueued_with(
                  job: :update_top_redirection,
                  args: {
                    user_id: user.id,
                    redirected_at: Time.zone.now.to_s,
                  },
                  at: Time.zone.now + delay,
                ) do
                  expect(user.user_option.redirected_to_top).to eq(
                    reason: I18n.t("redirected_to_top_reasons.new_user"),
                    period: :monthly,
                  )
                end
              end
            end

            it "has no reason for later visits" do
              user.user_option.expects(:last_redirected_to_top_at).returns(10.minutes.ago)
              user.user_option.expects(:update_last_redirected_to_top!).never

              expect(user.user_option.redirected_to_top).to eq(nil)
            end
          end

          describe "an older user" do
            before { user.stubs(:trust_level).returns(1) }

            it "has a reason when the user has been absent for a month" do
              user.last_seen_at = 2.months.ago
              user.user_option.expects(:update_last_redirected_to_top!).once

              expect(user.user_option.redirected_to_top).to eq(
                reason: I18n.t("redirected_to_top_reasons.not_seen_in_a_month"),
                period: :monthly,
              )
            end
          end
        end
      end
    end
  end

  describe ".user_tzinfo" do
    fab!(:user)

    context "with user with valid timezone given" do
      before { user.user_option.update(timezone: "Europe/Paris") }

      it "returns the expect timezone" do
        expect(UserOption.user_tzinfo(user.id)).to eq(
          ActiveSupport::TimeZone.find_tzinfo("Europe/Paris"),
        )
      end

      it "works for Europe/Kyiv" do
        user.user_option.update(timezone: "Europe/Kyiv")
        expect(UserOption.user_tzinfo(user.id)).to eq(
          ActiveSupport::TimeZone.find_tzinfo("Europe/Kyiv"),
        )
      end
    end

    context "with user with invalid timezone given" do
      before { user.user_option.update(timezone: "Catopia/Catcity") }

      it "fallbacks to UTC" do
        expect(UserOption.user_tzinfo(user.id)).to eq(ActiveSupport::TimeZone.find_tzinfo("UTC"))
      end
    end
  end
end
