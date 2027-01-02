# frozen_string_literal: true

RSpec.describe UserHistory do
  describe "#actions" do
    context "when verifying enum sequence" do
      let!(:actions) { described_class.actions }

      it "'delete_user' should be at 1st position" do
        expect(actions[:delete_user]).to eq(1)
      end

      it "'change_site_text' should be at 29th position" do
        expect(actions[:change_site_text]).to eq(29)
      end

      it "keeps ACL owner actions at their assigned positions" do
        expect(
          actions.values_at(:add_access_control_list_owner, :remove_access_control_list_owner),
        ).to eq([133, 134])
        expect(described_class.staff_actions).to include(
          :add_access_control_list_owner,
          :remove_access_control_list_owner,
        )
      end
    end
  end

  describe "#staff_action_records" do
    context "with some records" do
      fab!(:admin)

      let(:custom_type) { "confirmed_ham" }
      let!(:change_site_setting) do
        UserHistory.create!(
          action: UserHistory.actions[:change_site_setting],
          subject: "title",
          previous_value: "Old",
          new_value: "New",
        )
      end
      let!(:change_trust_level) do
        UserHistory.create!(
          action: UserHistory.actions[:change_trust_level],
          target_user_id: Fabricate(:user).id,
          details: "stuff happened",
        )
      end
      let!(:custom_history) do
        StaffActionLogger.new(admin).log_custom("confirmed_ham", admin_only: true)
      end

      it "returns all records for admins" do
        records = described_class.staff_action_records(admin).to_a
        expect(records.size).to eq(3)
      end

      it "only returns moderator-visible actions to moderators (allowlist approach)" do
        records = described_class.staff_action_records(Fabricate(:moderator)).to_a
        expect(records).to contain_exactly(change_trust_level)
        expect(records).not_to include(change_site_setting, custom_history)
      end

      it "filters by action" do
        records =
          described_class.staff_action_records(
            admin,
            action_id: change_site_setting.action_before_type_cast,
          ).to_a
        expect(records.size).to eq(1)
        expect(records.first).to eq(change_site_setting)
      end

      it "filters by action_name" do
        records =
          described_class.staff_action_records(admin, action_name: "change_site_setting").to_a
        expect(records.size).to eq(1)
        expect(records.first).to eq(change_site_setting)
      end

      it "Uses action_name as custom_type when searching for custom_staff logs" do
        records =
          described_class.staff_action_records(
            admin,
            action_name: custom_type,
            action_id: described_class.actions[:custom_staff],
          ).to_a

        expect(records.size).to eq(1)
        expect(records.first).to eq(custom_history)
      end

      describe "searching" do
        fab!(:moderator)
        fab!(:sam) { Fabricate(:user, username: "sam_smith") }

        def search(term, viewer: admin)
          described_class.staff_action_records(viewer, search: term)
        end

        before { change_trust_level.update!(target_user_id: sam.id) }

        it "finds staff users, target users, subjects and details" do
          expect(search("AM_SM")).to contain_exactly(change_trust_level)
          expect(search("TITL")).to contain_exactly(change_site_setting)
          expect(search("happened")).to contain_exactly(change_trust_level)
          expect(search("old")).to contain_exactly(change_site_setting)
          expect(search(admin.username)).to contain_exactly(custom_history)
          expect(search("nothing like it")).to be_empty
        end

        it "takes wildcards literally" do
          expect(search("t%e")).to be_empty
        end

        it "adds to the other filters" do
          records =
            described_class.staff_action_records(
              admin,
              search: "sam",
              action_name: "change_site_setting",
            )
          expect(records).to be_empty
        end

        it "doesn't search details or admin-only actions for moderators" do
          expect(search("sam", viewer: moderator)).to contain_exactly(change_trust_level)
          expect(search("happened", viewer: moderator)).to be_empty
          expect(search("title", viewer: moderator)).to be_empty
        end
      end

      it "filters by start and/or end date" do
        freeze_time

        10.times do |i|
          Fabricate(
            :user_history,
            action: UserHistory.actions[:suspend_user],
            created_at: i.days.ago,
          )
        end

        records =
          described_class.staff_action_records(admin, start_date: 7.days.ago, end_date: 2.days.ago)

        expect(records.size).to eq(7 - 2 + 1)
      end
    end
  end

  describe ".site_setting_excluded_actions" do
    it "excludes category actions when moderators_manage_categories is disabled" do
      SiteSetting.moderators_manage_categories = false
      expect(described_class.site_setting_excluded_actions).to include(
        :create_category,
        :change_category_settings,
        :delete_category,
      )
    end

    it "includes category actions when moderators_manage_categories is enabled" do
      SiteSetting.moderators_manage_categories = true
      expect(described_class.site_setting_excluded_actions).not_to include(
        :create_category,
        :change_category_settings,
        :delete_category,
      )
    end

    it "excludes trust level actions when moderators_change_trust_levels is disabled" do
      SiteSetting.moderators_change_trust_levels = false
      expect(described_class.site_setting_excluded_actions).to include(
        :change_trust_level,
        :lock_trust_level,
        :unlock_trust_level,
      )
    end

    it "includes trust level actions when moderators_change_trust_levels is enabled" do
      SiteSetting.moderators_change_trust_levels = true
      expect(described_class.site_setting_excluded_actions).not_to include(
        :change_trust_level,
        :lock_trust_level,
        :unlock_trust_level,
      )
    end

    it "excludes email actions when moderators_view_emails is disabled" do
      SiteSetting.moderators_view_emails = false
      expect(described_class.site_setting_excluded_actions).to include(
        :check_email,
        :add_email,
        :update_email,
        :destroy_email,
      )
    end

    it "includes email actions when moderators_view_emails is enabled" do
      SiteSetting.moderators_view_emails = true
      expect(described_class.site_setting_excluded_actions).not_to include(
        :check_email,
        :add_email,
        :update_email,
        :destroy_email,
      )
    end
  end

  describe ".moderator_visible_action_ids" do
    it "returns action IDs for moderator-visible actions" do
      ids = described_class.moderator_visible_action_ids
      expect(ids).to include(described_class.actions[:suspend_user])
      expect(ids).to include(described_class.actions[:delete_topic])
      expect(ids).not_to include(described_class.actions[:change_site_setting])
    end

    it "responds dynamically to site setting changes" do
      SiteSetting.moderators_manage_categories = true
      expect(described_class.moderator_visible_action_ids).to include(
        described_class.actions[:create_category],
      )

      SiteSetting.moderators_manage_categories = false
      expect(described_class.moderator_visible_action_ids).not_to include(
        described_class.actions[:create_category],
      )
    end
  end

  describe "#context_with_ips_masked" do
    def masked(context)
      described_class.new(context: context).context_with_ips_masked("[hidden]")
    end

    it "masks IPv4 addresses inside free-form context" do
      expect(masked("Same IP address (42.42.42.42) as other users")).to eq(
        "Same IP address ([hidden]) as other users",
      )
      expect(masked("Matched 42.42.42.42 and 198.51.100.7.")).to eq(
        "Matched [hidden] and [hidden].",
      )
    end

    it "masks IPv6 addresses inside free-form context" do
      %w[2001:db8::1 2001:db8:1234:: ::1 ::ffff:1.2.3.4 2001:db8:0:0:0:0:0:1].each do |address|
        expect(masked("Same IP address (#{address}) as other users")).to eq(
          "Same IP address ([hidden]) as other users",
        )
      end
    end

    it "keeps punctuation that surrounds an address" do
      expect(masked("Matched 2001:db8::1.")).to eq("Matched [hidden].")
      expect(masked("Matched 2001:db8:1234::.")).to eq("Matched [hidden].")
      expect(masked("Matched :2001:db8::1")).to eq("Matched :[hidden]")
    end

    it "leaves class names, usernames, dates and invalid addresses alone" do
      [
        "Same IP address as bob_smith",
        "Deleted while reviewing Jobs::Base failures",
        "Deleted while reviewing Service::Base failures",
        "Discourse::Plugin raised",
        "Inactive user since 2026-11-06",
        "Deleted at 12:30 :: spam",
        "Matched 999.999.999.999",
        "",
        nil,
      ].each { |context| expect(masked(context)).to eq(context) }
    end
  end
end
