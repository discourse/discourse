# frozen_string_literal: true

require "discourse_ip_info"
require "rotp"

RSpec.describe Admin::UsersController do
  fab!(:admin)
  fab!(:another_admin, :admin)
  fab!(:moderator)
  fab!(:user)
  fab!(:coding_horror)

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns success with JSON" do
        get "/admin/users/list.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body).to be_present
      end

      it "loads second-factor status in batches" do
        Fabricate(:user_second_factor_totp, user: user)
        Fabricate(:user_security_key, user: coding_horror)
        Fabricate(:passkey_with_random_credential, user: moderator)

        queries = track_sql_queries { get "/admin/users/list/active.json" }

        users_by_id = response.parsed_body.index_by { |serialized_user| serialized_user["id"] }
        expect(users_by_id[user.id]["second_factor_enabled"]).to eq(true)
        expect(users_by_id[coding_horror.id]["second_factor_enabled"]).to eq(true)
        expect(users_by_id[moderator.id]).not_to have_key("second_factor_enabled")
        expect(queries.count { |query| query.include?('FROM "user_second_factors"') }).to eq(1)
        expect(queries.count { |query| query.include?('FROM "user_security_keys"') }).to eq(1)
      end

      it "returns silence reason when user is silenced" do
        silencer =
          UserSilencer.new(
            user,
            admin,
            message: :too_many_spam_flags,
            reason: "because I said so",
            keep_posts: true,
          )
        silencer.silence

        get "/admin/users/list.json"
        expect(response.status).to eq(200)

        silenced_user = response.parsed_body.find { |u| u["id"] == user.id }
        expect(silenced_user["silence_reason"]).to eq("because I said so")
      end

      it "returns suspend reason when user is suspended" do
        UserSuspender.new(
          user,
          suspended_till: 1.year.from_now,
          reason: "because I said so",
          by_user: admin,
        ).suspend

        get "/admin/users/list.json"
        expect(response.status).to eq(200)

        suspended_user = response.parsed_body.find { |u| u["id"] == user.id }
        expect(suspended_user["suspend_reason"]).to eq("because I said so")
      end

      it "reports an already-suspended user as not suspendable" do
        UserSuspender.new(
          user,
          suspended_till: 1.year.from_now,
          reason: "spam",
          by_user: admin,
        ).suspend

        get "/admin/users/list/suspended.json"
        expect(response.status).to eq(200)

        suspended_user = response.parsed_body.find { |u| u["id"] == user.id }
        expect(suspended_user["can_be_suspended"]).to eq(false)
      end

      it "filters by activation status on the new tab" do
        not_activated_user = Fabricate(:user, active: false)

        get "/admin/users/list/new.json", params: { activation: "not_activated" }
        expect(response.status).to eq(200)

        ids = response.parsed_body.map { |u| u["id"] }
        expect(ids).to include(not_activated_user.id)
        expect(ids).not_to include(admin.id)
      end

      it "filters by multiple usernames or emails at once" do
        user_one = Fabricate(:user, username: "bulk_user_1")
        user_two = Fabricate(:user, email: "bulk2@example.com")

        get "/admin/users/list.json", params: { filter: "bulk_user_1,bulk2@example.com" }
        expect(response.status).to eq(200)

        ids = response.parsed_body.map { |u| u["id"] }
        expect(ids).to contain_exactly(user_one.id, user_two.id)
      end

      it "returns a 400 when the filter has too many terms" do
        filter = (0..AdminUserIndexQuery::MAX_FILTER_TERMS).map { |i| "u#{i}" }.join(",")

        get "/admin/users/list.json", params: { filter: filter }
        expect(response.status).to eq(400)
      end

      context "when showing emails" do
        it "returns email for all the users" do
          get "/admin/users/list.json", params: { show_emails: "true" }
          expect(response.status).to eq(200)
          data = response.parsed_body
          data.each { |user| expect(user["email"]).to be_present }
        end

        it "logs only 1 entry" do
          expect do get "/admin/users/list.json", params: { show_emails: "true" } end.to change {
            UserHistory.where(
              action: UserHistory.actions[:check_email],
              acting_user_id: admin.id,
            ).count
          }.by(1)
          expect(response.status).to eq(200)
        end

        it "can be ordered by emails" do
          get "/admin/users/list.json", params: { show_emails: "true", order: "email" }
          expect(response.status).to eq(200)
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "returns users" do
        get "/admin/users/list.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to be_present
      end

      it "doesn't return staged user emails when moderators_view_emails is disabled" do
        SiteSetting.moderators_view_emails = false
        staged_user = Fabricate(:staged, email: "staged@example.com")
        Fabricate(:secondary_email, user: staged_user, email: "staged-secondary@example.com")

        get "/admin/users/list.json", params: { query: "staged", show_emails: "true" }

        expect(response.status).to eq(200)
        listed_user =
          response.parsed_body.find { |listed_user| listed_user["id"] == staged_user.id }
        expect(listed_user).to be_present
        expect(listed_user["email"]).to eq(nil)
        expect(listed_user["secondary_emails"]).to eq(nil)
      end

      it "returns users with the same IP as a user" do
        target_user = Fabricate(:user, ip_address: "42.42.42.42")
        same_ip_user = Fabricate(:user, ip_address: "42.42.42.42")
        Fabricate(:user, ip_address: "43.43.43.43")

        get "/admin/users/list.json",
            params: {
              same_ip_user_id: target_user.id,
              exclude: target_user.id,
              order: "trust_level DESC",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |result| result["id"] }).to contain_exactly(
          same_ip_user.id,
        )
      end

      it "does not allow raw IP searches when IP viewing is disabled" do
        SiteSetting.moderators_view_ips = false
        user_with_ip = Fabricate(:user, ip_address: "42.42.42.42")

        get "/admin/users/list.json", params: { filter: user_with_ip.ip_address }

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |result| result["id"] }).not_to include(user_with_ip.id)
      end

      it "ignores raw IP filters when searching by a server-resolved same-IP user" do
        SiteSetting.moderators_view_ips = false
        target_user = Fabricate(:user, ip_address: "42.42.42.42")
        same_ip_user = Fabricate(:user, ip_address: "42.42.42.42")
        Fabricate(:user, ip_address: "43.43.43.43")

        get "/admin/users/list.json",
            params: {
              same_ip_user_id: target_user.id,
              exclude: target_user.id,
              filter: "43.43.43.43",
              ip: "43.43.43.43",
              order: "trust_level DESC",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |result| result["id"] }).to contain_exactly(
          same_ip_user.id,
        )
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "denies access with a 404 response" do
        get "/admin/users/list.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    describe "bot creators" do
      fab!(:creator, :admin)
      fab!(:bot) do
        Fabricate(:user, id: -1300, username: "attributed_bot", approved_by_id: admin.id)
      end

      def creator_lookup_queries(queries)
        queries.select do |sql|
          sql.match?(/FROM\s+"?user_histories"?/i) &&
            sql.match?(/JOIN\s+"?users"?\s+(?:AS\s+)?"?(?:bot_creators|creators)"?\b/i)
        end
      end

      it "attributes a bot to its audit actor using the actor's current username, not its approver" do
        StaffActionLogger.new(creator).log_bot_creation(bot)
        creator.update!(username: "RenamedCreator")
        sign_in(admin)

        get "/admin/users/list/bots.json", params: { filter: bot.username }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to contain_exactly(
          a_hash_including(
            "id" => bot.id,
            "bot_creator" => {
              "username" => creator.username,
              "avatar_template" => creator.avatar_template,
              "url" => "/admin/users/#{creator.id}/renamedcreator",
            },
          ),
        )
      end

      it "includes the subfolder and encodes the lowercase Unicode creator username" do
        SiteSetting.unicode_usernames = true
        creator.update!(username: "Élève")
        StaffActionLogger.new(creator).log_bot_creation(bot)
        set_subfolder "/forum"
        sign_in(admin)

        get "/admin/users/list/bots.json", params: { filter: bot.username }

        expect(response.status).to eq(200)
        expect(response.parsed_body.first["bot_creator"]).to eq(
          "username" => creator.username,
          "avatar_template" => creator.avatar_template,
          "url" => "/forum/admin/users/#{creator.id}/%C3%A9l%C3%A8ve",
        )
      end

      it "omits attribution when no creation event is recorded, even when an approver exists" do
        sign_in(admin)

        get "/admin/users/list/bots.json", params: { filter: bot.username }

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |user| user["id"] }).to eq([bot.id])
        expect(response.parsed_body.first).not_to have_key("bot_creator")
      end

      it "omits attribution when the first creator was deleted despite a later live actor" do
        StaffActionLogger.new(creator).log_bot_creation(bot)
        StaffActionLogger.new(admin).log_bot_creation(bot)
        creator.delete
        sign_in(admin)

        get "/admin/users/list/bots.json", params: { filter: bot.username }

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |user| user["id"] }).to eq([bot.id])
        expect(response.parsed_body.first).not_to have_key("bot_creator")
      end

      it "lets moderators list bots without exposing attribution or querying creators" do
        StaffActionLogger.new(creator).log_bot_creation(bot)
        sign_in(moderator)

        queries =
          track_sql_queries { get "/admin/users/list/bots.json", params: { filter: bot.username } }

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |user| user["id"] }).to eq([bot.id])
        expect(response.parsed_body.first).not_to have_key("bot_creator")
        expect(creator_lookup_queries(queries)).to be_empty
      end

      it "keeps creator metadata and creator lookups off the other user tabs" do
        StaffActionLogger.new(creator).log_bot_creation(bot)
        sign_in(admin)

        %w[active new staff].each do |tab|
          queries = track_sql_queries { get "/admin/users/list/#{tab}.json" }

          expect(response.status).to eq(200)
          expect(response.parsed_body).to be_present
          expect(response.parsed_body).to all(satisfy { |user| !user.key?("bot_creator") })
          expect(creator_lookup_queries(queries)).to be_empty
        end
      end

      it "loads creators once for one or many bots without lazy creator queries while serializing" do
        StaffActionLogger.new(creator).log_bot_creation(bot)
        sign_in(admin)
        get "/admin/users/list/bots.json", params: { filter: bot.username }

        queries_for_one =
          track_sql_queries { get "/admin/users/list/bots.json", params: { filter: bot.username } }
        expect(response.status).to eq(200)
        expect(response.parsed_body.first.dig("bot_creator", "username")).to eq(creator.username)

        bots = [bot]
        4.times do |index|
          additional_bot = Fabricate(:user, id: -1301 - index, username: "attributed_bot_#{index}")
          additional_creator = Fabricate(:admin)
          StaffActionLogger.new(additional_creator).log_bot_creation(additional_bot)
          bots << additional_bot
        end

        queries_for_many =
          track_sql_queries do
            get "/admin/users/list/bots.json", params: { filter: "attributed_bot" }
          end

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |user| user["id"] }).to match_array(bots.map(&:id))
        expect(response.parsed_body).to all(include("bot_creator" => a_hash_including("username")))
        expect(creator_lookup_queries(queries_for_one).size).to eq(1)
        expect(creator_lookup_queries(queries_for_many).size).to eq(1)
        expect(queries_for_many.count { |sql| sql.match?(/FROM\s+"?users"?\b/i) }).to eq(
          queries_for_one.count { |sql| sql.match?(/FROM\s+"?users"?\b/i) },
        )
      end
    end
  end

  describe "#show" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      context "with an existing user" do
        it "returns success" do
          get "/admin/users/#{user.id}.json"
          expect(response.status).to eq(200)
        end

        it "includes associated accounts" do
          user.user_associated_accounts.create!(
            provider_name: "pluginauth",
            provider_uid: "pluginauth_uid",
          )

          get "/admin/users/#{user.id}.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["external_ids"].size).to eq(1)
          expect(response.parsed_body["external_ids"]["pluginauth"]).to eq("pluginauth_uid")
        end
      end

      it "returns silence reason when user is silenced" do
        put "/admin/users/#{user.id}/silence.json",
            params: {
              reason: "because I said so",
              post_action: "delete",
              silenced_till: 2.days.from_now,
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["silence"]["silence_reason"]).to eq("because I said so")

        get "/admin/users/#{user.id}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["silence_reason"]).to eq("because I said so")
      end

      it "does not leak the message body in the public silence_reason" do
        put "/admin/users/#{user.id}/silence.json",
            params: {
              reason: "because I said so",
              message: "private email body",
              post_action: "delete",
              silenced_till: 2.days.from_now,
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["silence"]["silence_reason"]).to eq("because I said so")
        expect(response.parsed_body["silence"]["full_silence_reason"]).to eq(
          "because I said so\n\nprivate email body",
        )

        get "/admin/users/#{user.id}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["silence_reason"]).to eq("because I said so")
        expect(response.parsed_body["full_silence_reason"]).to eq(
          "because I said so<br><br>private email body",
        )
      end

      context "with a non-existing user" do
        it "returns 404 error" do
          get "/admin/users/0.json"
          expect(response.status).to eq(404)
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "returns user" do
        get "/admin/users/#{user.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["id"]).to eq(user.id)
      end

      it "returns SSO details when moderators can view them" do
        sso_record =
          Fabricate(:single_sign_on_record, user: user, external_id: "discourse_connect_user")
        SiteSetting.moderators_view_sso_details = true

        get "/admin/users/#{user.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("single_sign_on_record", "external_id")).to eq(
          sso_record.external_id,
        )
      end

      it "hides SSO details by default" do
        Fabricate(:single_sign_on_record, user: user)

        get "/admin/users/#{user.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("single_sign_on_record")
      end

      it "includes count of similar users" do
        Fabricate(:user, ip_address: "88.88.88.88")
        Fabricate(:admin, ip_address: user.ip_address)
        Fabricate(:moderator, ip_address: user.ip_address)
        _similar_user = Fabricate(:user, ip_address: user.ip_address)

        get "/admin/users/#{user.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["similar_users_count"]).to eq(1)
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "denies access with a 404 response" do
        get "/admin/users/#{user.id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#similar_users" do
    before { sign_in(admin) }

    it "includes similar users who aren't admin or mods" do
      Fabricate(:user, ip_address: "88.88.88.88")
      Fabricate(:admin, ip_address: user.ip_address)
      Fabricate(:moderator, ip_address: user.ip_address)
      similar_user = Fabricate(:user, ip_address: user.ip_address)

      get "/admin/users/#{user.id}/similar-users.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |u| u["id"] }).to contain_exactly(similar_user.id)
    end

    it "includes penalizability of each similar user" do
      Fabricate(:user, ip_address: user.ip_address)

      get "/admin/users/#{user.id}/similar-users.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["users"]).to all(
        include("can_be_suspended" => true, "can_be_silenced" => true),
      )
    end

    it "loads second-factor status in batches" do
      SiteSetting.enable_local_logins = false
      SiteSetting.enforce_second_factor_on_external_auth = true

      totp_user = Fabricate(:user, ip_address: user.ip_address)
      security_key_user = Fabricate(:user, ip_address: user.ip_address)
      passkey_user = Fabricate(:user, ip_address: user.ip_address)
      Fabricate(:user_second_factor_totp, user: totp_user)
      Fabricate(:user_security_key, user: security_key_user)
      Fabricate(:passkey_with_random_credential, user: passkey_user)

      queries = track_sql_queries { get "/admin/users/#{user.id}/similar-users.json" }

      expect(response.status).to eq(200)
      users_by_id =
        response.parsed_body["users"].index_by { |serialized_user| serialized_user["id"] }
      expect(users_by_id[totp_user.id]["second_factor_enabled"]).to eq(true)
      expect(users_by_id[security_key_user.id]["second_factor_enabled"]).to eq(true)
      expect(users_by_id[passkey_user.id]).not_to have_key("second_factor_enabled")
      expect(queries.count { |query| query.include?('FROM "user_second_factors"') }).to eq(1)
      expect(queries.count { |query| query.include?('FROM "user_security_keys"') }).to eq(1)
    end
  end

  describe "#approve" do
    let(:evil_trout) { Fabricate(:evil_trout) }

    before { SiteSetting.must_approve_users = true }

    shared_examples "user approval possible" do
      it "approves without a reviewable when signup approval is disabled" do
        SiteSetting.must_approve_users = false
        SiteSetting.invite_only = false
        evil_trout.update!(active: true, approved: false)
        expect(ReviewableUser.find_by(target: evil_trout)).to be_nil

        put "/admin/users/#{evil_trout.id}/approve.json"

        expect(response.status).to eq(200)
        expect(evil_trout.reload).to be_approved
        expect(ReviewableUser.find_by(target: evil_trout)).to be_approved
        expect(
          UserHistory.where(
            action: UserHistory.actions[:approve_user],
            target_user_id: evil_trout.id,
          ).count,
        ).to eq(1)
      end

      it "creates a reviewable if one does not exist" do
        evil_trout.update!(active: true)
        expect(ReviewableUser.find_by(target: evil_trout)).to be_blank

        put "/admin/users/#{evil_trout.id}/approve.json"

        expect(response.code).to eq("200")
        expect(ReviewableUser.find_by(target: evil_trout)).to be_present
        expect(evil_trout.reload).to be_approved
      end

      it "calls approve" do
        Jobs.run_immediately!
        evil_trout.activate

        put "/admin/users/#{evil_trout.id}/approve.json"

        expect(response.status).to eq(200)
        evil_trout.reload
        expect(evil_trout.approved).to eq(true)
        expect(
          UserHistory.where(
            action: UserHistory.actions[:approve_user],
            target_user_id: evil_trout.id,
          ).count,
        ).to eq(1)
      end

      it "approves a user whose previous reviewable was rejected" do
        evil_trout.update!(active: true)
        reviewable =
          Fabricate(:reviewable_user, target: evil_trout, status: Reviewable.statuses[:rejected])

        put "/admin/users/#{evil_trout.id}/approve.json"

        expect(response.status).to eq(200)
        expect(evil_trout.reload).to be_approved
        expect(reviewable.reload).to be_approved
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "user approval possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "user approval possible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents user approvals with a 404 response" do
        put "/admin/users/#{evil_trout.id}/approve.json"

        evil_trout.reload

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(evil_trout.approved).to eq(false)
      end
    end
  end

  describe "#approve_bulk" do
    let(:evil_trout) { Fabricate(:evil_trout) }

    before { SiteSetting.must_approve_users = true }

    shared_examples "bulk user approval possible" do
      it "does nothing without users" do
        put "/admin/users/approve-bulk.json"
        evil_trout.reload
        expect(response.status).to eq(200)
        expect(evil_trout.approved).to eq(false)
      end

      it "approves the user when permitted" do
        Jobs.run_immediately!
        evil_trout.activate
        put "/admin/users/approve-bulk.json", params: { users: [evil_trout.id] }
        expect(response.status).to eq(200)
        evil_trout.reload
        expect(evil_trout.approved).to eq(true)
      end

      it "approves a user whose previous reviewable was rejected" do
        evil_trout.update!(active: true)
        reviewable =
          Fabricate(:reviewable_user, target: evil_trout, status: Reviewable.statuses[:rejected])

        put "/admin/users/approve-bulk.json", params: { users: [evil_trout.id] }

        expect(response.status).to eq(200)
        expect(evil_trout.reload).to be_approved
        expect(reviewable.reload).to be_approved
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "bulk user approval possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "bulk user approval possible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents bulk user approvals with a 404 response" do
        put "/admin/users/approve-bulk.json", params: { users: [evil_trout.id] }

        evil_trout.reload
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(evil_trout.approved).to eq(false)
      end
    end
  end

  describe "#suspend" do
    fab!(:created_post) { Fabricate(:post, user:) }
    fab!(:other_user, :user)
    let(:suspend_params) do
      { suspend_until: 5.hours.from_now, reason: "because of this post", post_id: created_post.id }
    end

    shared_examples "suspension of active user possible" do
      it "suspends user" do
        expect(user).not_to be_suspended

        expect do
          put "/admin/users/#{user.id}/suspend.json",
              params: {
                suspend_until: 5.hours.from_now,
                reason: "because I said so",
              }
        end.not_to change { Jobs::CriticalUserEmail.jobs.size }

        expect(response.status).to eq(200)

        user.reload
        expect(user).to be_suspended
        expect(user.suspended_at).to be_present
        expect(user.suspended_till).to be_present
        expect(user.suspend_record).to be_present

        log = UserHistory.where(target_user_id: user.id).order("id desc").first
        expect(log.details).to match(/because I said so/)
      end
    end

    shared_examples "suspension of staff users" do
      it "doesn't allow suspending a staff user" do
        put "/admin/users/#{another_admin.id}/suspend.json",
            params: {
              suspend_until: 5.hours.from_now,
              reason: "naughty boy",
            }

        expect(response.status).to eq(403)
        expect(another_admin.reload).not_to be_suspended
      end

      it "doesn't allow suspending a staff user via other_user_ids" do
        put "/admin/users/#{user.id}/suspend.json",
            params: {
              suspend_until: 5.hours.from_now,
              reason: "naughty boy",
              other_user_ids: [another_admin.id],
            }

        expect(response.status).to eq(403)
        expect(user.reload).not_to be_suspended
        expect(another_admin.reload).not_to be_suspended
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "suspension of active user possible"
      include_examples "suspension of staff users"

      it "emails the preset reason in the recipient's locale at delivery time" do
        SiteSetting.allowed_user_locales = "all"
        message = "Please follow the community guidelines."
        reason_key = "admin_js.admin.user.suspend_reasons.combative"

        put "/admin/users/#{user.id}/suspend.json",
            params: {
              suspend_until: 1.day.from_now,
              reason_key: "combative",
              message:,
            }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("suspension", "suspend_reason")).to eq(
          I18n.t(reason_key, locale: :en),
        )
        expect(user.suspend_record.details).to eq(
          "#{I18n.t(reason_key, locale: :en)}\n\n#{message}",
        )

        user.update!(locale: "de")
        Jobs::CriticalUserEmail.drain

        email = ActionMailer::Base.deliveries.sole
        expect(email.to).to eq([user.email])
        expect(email.text_part.body.decoded).to include(I18n.t(reason_key, locale: :de), message)
      end

      it "checks if user is suspended" do
        put "/admin/users/#{user.id}/suspend.json",
            params: {
              suspend_until: 5.hours.from_now,
              reason: "because I said so",
            }

        put "/admin/users/#{user.id}/suspend.json",
            params: {
              suspend_until: 5.hours.from_now,
              reason: "because I said so too",
            }

        expect(response.status).to eq(409)
        expect(response.parsed_body["message"]).to eq(
          I18n.t(
            "user.already_suspended",
            staff: admin.username,
            time_ago:
              AgeWords.time_ago_in_words(
                user.suspend_record.created_at,
                true,
                scope: :"datetime.distance_in_words_verbose",
              ),
          ),
        )
      end

      context "with webhook" do
        fab!(:user_web_hook)

        it "enqueues a user_suspended webhook event" do
          expect do
            put "/admin/users/#{user.id}/suspend.json",
                params: {
                  suspend_until: 5.hours.from_now,
                  reason: "because I said so",
                }
          end.to change { Jobs::EmitWebHookEvent.jobs.size }.by(2)

          user.reload
          job_args =
            Jobs::EmitWebHookEvent.jobs.last["args"].find do |args|
              args["event_name"] == "user_suspended"
            end
          expect(job_args).to be_present
          expect(job_args["id"]).to eq(user.id)
          expect(job_args["payload"]).to eq(WebHook.generate_payload(:user, user))
        end
      end

      it "fails the request if the reason is too long" do
        expect(user).not_to be_suspended
        put "/admin/users/#{user.id}/suspend.json",
            params: {
              reason: "x" * 301,
              suspend_until: 5.hours.from_now,
            }
        expect(response.status).to eq(400)
        user.reload
        expect(user).not_to be_suspended
      end

      it "requires suspend_until and reason" do
        expect(user).not_to be_suspended
        put "/admin/users/#{user.id}/suspend.json", params: {}
        expect(response.status).to eq(400)
        user.reload
        expect(user).not_to be_suspended

        expect(user).not_to be_suspended
        put "/admin/users/#{user.id}/suspend.json", params: { suspend_until: 5.hours.from_now }
        expect(response.status).to eq(400)
        user.reload
        expect(user).not_to be_suspended
      end

      it "fails the request if other_user_ids is too big" do
        another_user = Fabricate(:user)
        other_user_ids = [another_user.id]
        other_user_ids.push(*(1..304).to_a)

        put "/admin/users/#{user.id}/suspend.json",
            params: {
              reason: "because I said so",
              suspend_until: 5.hours.from_now,
              other_user_ids:,
            }

        expect(response.status).to eq(400)

        user.reload
        expect(user).not_to be_suspended

        another_user.reload
        expect(another_user).not_to be_suspended
      end

      context "with an associated post" do
        it "can have an associated post" do
          put "/admin/users/#{user.id}/suspend.json", params: suspend_params

          expect(response.status).to eq(200)

          log = UserHistory.where(target_user_id: user.id).order("id desc").first
          expect(log.post_id).to eq(created_post.id)
        end

        it "can delete an associated post" do
          put "/admin/users/#{user.id}/suspend.json",
              params: suspend_params.merge(post_action: "delete")
          created_post.reload
          expect(created_post.deleted_at).to be_present
          expect(response.status).to eq(200)
        end

        it "preserves category topics" do
          c = Fabricate(:category_with_definition, user:)
          cat_post = c.topic.posts.first
          put(
            "/admin/users/#{user.id}/suspend.json",
            params: suspend_params.merge(post_action: "delete", post_id: cat_post.id),
          )
          cat_post.reload
          expect(cat_post.deleted_at).to be_blank
          expect(response.status).to eq(200)
        end

        it "preserves category topics when deleting replies" do
          c = Fabricate(:category_with_definition, user:)
          cat_post = c.topic.posts.first
          put(
            "/admin/users/#{user.id}/suspend.json",
            params: suspend_params.merge(post_action: "delete_replies", post_id: cat_post.id),
          )
          cat_post.reload
          expect(cat_post.deleted_at).to be_blank
          expect(response.status).to eq(200)
        end

        it "can delete an associated post and its replies" do
          reply =
            PostCreator.create(
              Fabricate(:user),
              raw: "this is the reply text",
              reply_to_post_number: created_post.post_number,
              topic_id: created_post.topic_id,
            )
          nested_reply =
            PostCreator.create(
              Fabricate(:user),
              raw: "this is the reply text2",
              reply_to_post_number: reply.post_number,
              topic_id: created_post.topic_id,
            )
          put "/admin/users/#{user.id}/suspend.json",
              params: suspend_params.merge(post_action: "delete_replies")
          expect(created_post.reload.deleted_at).to be_present
          expect(reply.reload.deleted_at).to be_present
          expect(nested_reply.reload.deleted_at).to be_present
          expect(response.status).to eq(200)
        end

        it "can edit an associated post" do
          put "/admin/users/#{user.id}/suspend.json",
              params:
                suspend_params.merge(post_action: "edit", post_edit: "this is the edited content")

          expect(response.status).to eq(200)
          created_post.reload
          expect(created_post.deleted_at).to be_blank
          expect(created_post.raw).to eq("this is the edited content")
          expect(response.status).to eq(200)
        end
      end

      it "can send a message to the user" do
        put "/admin/users/#{user.id}/suspend.json",
            params: {
              suspend_until: 10.days.from_now,
              reason: "short reason",
              message: "long reason",
            }

        expect(response.status).to eq(200)

        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
        job_args = Jobs::CriticalUserEmail.jobs.first["args"].first
        expect(job_args["type"]).to eq("account_suspended")
        expect(job_args["user_id"]).to eq(user.id)

        log = UserHistory.where(target_user_id: user.id).order("id desc").first
        expect(log).to be_present
        expect(log.details).to match(/short reason/)
        expect(log.details).to match(/long reason/)
      end

      it "also prevents use of any api keys" do
        api_key = Fabricate(:api_key, user: user)
        post "/bookmarks.json",
             params: {
               bookmarkable_id: Fabricate(:post).id,
               bookmarkable_type: "Post",
             },
             headers: {
               HTTP_API_KEY: api_key.key,
             }
        expect(response.status).to eq(200)

        put "/admin/users/#{user.id}/suspend.json", params: suspend_params
        expect(response.status).to eq(200)

        user.reload
        expect(user).to be_suspended

        post "/bookmarks.json",
             params: {
               post_id: Fabricate(:post).id,
             },
             headers: {
               HTTP_API_KEY: api_key.key,
             }
        expect(response.status).to eq(403)
      end

      it "can silence multiple users" do
        put "/admin/users/#{user.id}/suspend.json",
            params: {
              suspend_until: 10.days.from_now,
              reason: "short reason",
              message: "long reason",
              other_user_ids: [other_user.id],
            }
        expect(response.status).to eq(200)
        expect(user.reload).to be_suspended
        expect(other_user.reload).to be_suspended
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "suspension of active user possible"
      include_examples "suspension of staff users"

      it "cannot edit a static doc post" do
        static_doc_post = Fabricate(:post, user:)
        SiteSetting.tos_topic_id = static_doc_post.topic_id

        put "/admin/users/#{user.id}/suspend.json",
            params: {
              suspend_until: 5.hours.from_now,
              reason: "reason",
              post_id: static_doc_post.id,
              post_action: "edit",
              post_edit: "edited content",
            }

        expect(response.status).to eq(200)
        expect(static_doc_post.reload.raw).not_to eq("edited content")
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents user suspensions with a 404 response" do
        expect do
          put "/admin/users/#{user.id}/suspend.json",
              params: {
                suspend_until: 5.hours.from_now,
                reason: "because I said so",
              }
        end.not_to change { Jobs::CriticalUserEmail.jobs.size }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))

        user.reload
        expect(user).not_to be_suspended
        expect(user.suspended_at).to be_nil
        expect(user.suspended_till).to be_nil
        expect(user.suspend_record).to be_nil
      end
    end
  end

  describe "#unsuspend" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      context "with webhook" do
        fab!(:user_web_hook)

        it "enqueues a user_unsuspended webhook event" do
          user.update!(suspended_at: DateTime.now, suspended_till: 2.years.from_now)

          expect do put "/admin/users/#{user.id}/unsuspend.json" end.to change {
            Jobs::EmitWebHookEvent.jobs.size
          }.by(1)

          user.reload
          job_args = Jobs::EmitWebHookEvent.jobs.last["args"].first
          expect(job_args["id"]).to eq(user.id)
          expect(job_args["payload"]).to eq(WebHook.generate_payload(:user, user))
        end
      end

      it "can unsuspend a user who was granted moderation while suspended" do
        user.update!(suspended_at: DateTime.now, suspended_till: 2.years.from_now)
        user.grant_moderation!

        expect(user.reload).to be_suspended
        expect(user).to be_moderator

        put "/admin/users/#{user.id}/unsuspend.json"

        expect(response.status).to eq(200)
        user.reload
        expect(user.suspended_till).to eq(nil)
        expect(user.suspended_at).to eq(nil)
        expect(user).not_to be_suspended
        expect(user).to be_moderator
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "prevents unsuspending a staff user" do
        another_admin.update!(suspended_at: DateTime.now, suspended_till: 2.years.from_now)
        other_moderator =
          Fabricate(:moderator, suspended_at: DateTime.now, suspended_till: 2.years.from_now)

        put "/admin/users/#{another_admin.id}/unsuspend.json"
        expect(response.status).to eq(403)
        expect(another_admin.reload).to be_suspended

        put "/admin/users/#{other_moderator.id}/unsuspend.json"
        expect(response.status).to eq(403)
        expect(other_moderator.reload).to be_suspended
      end

      it "can unsuspend a regular user" do
        user.update!(suspended_at: DateTime.now, suspended_till: 2.years.from_now)

        put "/admin/users/#{user.id}/unsuspend.json"
        expect(response.status).to eq(200)
        expect(user.reload).not_to be_suspended
      end
    end
  end

  describe "#revoke_admin" do
    fab!(:another_admin, :admin)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "updates the admin flag" do
        put "/admin/users/#{another_admin.id}/revoke_admin.json"
        expect(response.status).to eq(200)
        another_admin.reload
        expect(another_admin.admin).to eq(false)

        expect(response.parsed_body["can_be_merged"]).to eq(true)
        expect(response.parsed_body["can_be_deleted"]).to eq(true)
        expect(response.parsed_body["can_be_anonymized"]).to eq(true)
        expect(response.parsed_body["can_delete_all_posts"]).to eq(true)
      end
    end

    shared_examples "admin access revocation not allowed" do
      it "prevents revoking admin access with a 404 response" do
        put "/admin/users/#{another_admin.id}/revoke_admin.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        another_admin.reload
        expect(another_admin.admin).to eq(true)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "admin access revocation not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "admin access revocation not allowed"
    end
  end

  describe "#grant_admin" do
    fab!(:another_user) { coding_horror }

    after { Discourse.redis.flushdb }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns a 404 if the username doesn't exist" do
        put "/admin/users/123123/grant_admin.json"
        expect(response.status).to eq(404)
      end

      it "sends a confirmation email if the acting admin does not have a second factor method enabled" do
        expect(AdminConfirmation.exists_for?(another_user.id)).to eq(false)
        put "/admin/users/#{another_user.id}/grant_admin.json"
        expect(response.status).to eq(200)
        expect(AdminConfirmation.exists_for?(another_user.id)).to eq(true)
      end

      it "asks the acting admin for second factor if it is enabled" do
        Fabricate(:user_second_factor_totp, user: admin)

        put "/admin/users/#{another_user.id}/grant_admin.json", xhr: true

        expect(response.parsed_body["second_factor_challenge_nonce"]).to be_present
        expect(another_user.reload.admin).to eq(false)
      end

      it "grants admin if second factor is correct" do
        user_second_factor = Fabricate(:user_second_factor_totp, user: admin)

        put "/admin/users/#{another_user.id}/grant_admin.json", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        expect(nonce).to be_present
        expect(another_user.reload.admin).to eq(false)

        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
               second_factor_method: UserSecondFactor.methods[:totp],
             }
        res = response.parsed_body
        expect(response.status).to eq(200)
        expect(res["ok"]).to eq(true)
        expect(res["callback_method"]).to eq("PUT")
        expect(res["callback_path"]).to eq("/admin/users/#{another_user.id}/grant_admin.json")
        expect(res["redirect_url"]).to eq(
          "/admin/users/#{another_user.id}/#{another_user.username}",
        )
        expect(another_user.reload.admin).to eq(false)

        put res["callback_path"], params: { second_factor_nonce: nonce }
        expect(response.status).to eq(200)
        expect(another_user.reload.admin).to eq(true)
      end

      it "does not grant admin if second factor auth is not successful" do
        user_second_factor = Fabricate(:user_second_factor_totp, user: admin)

        put "/admin/users/#{another_user.id}/grant_admin.json", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        expect(nonce).to be_present
        expect(another_user.reload.admin).to eq(false)

        token = ROTP::TOTP.new(user_second_factor.data).now.to_i
        token = (token == 999_999 ? token - 1 : token + 1).to_s
        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_token: token,
               second_factor_method: UserSecondFactor.methods[:totp],
             }
        expect(response.status).to eq(400)
        expect(another_user.reload.admin).to eq(false)

        put "/admin/users/#{another_user.id}/grant_admin.json",
            params: {
              second_factor_nonce: nonce,
            }
        expect(response.status).to eq(401)
        expect(another_user.reload.admin).to eq(false)
      end

      it "does not grant admin if the acting admin loses permission in the middle of the process" do
        user_second_factor = Fabricate(:user_second_factor_totp, user: admin)

        put "/admin/users/#{another_user.id}/grant_admin.json", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        expect(nonce).to be_present
        expect(another_user.reload.admin).to eq(false)

        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
               second_factor_method: UserSecondFactor.methods[:totp],
             }
        res = response.parsed_body
        expect(response.status).to eq(200)
        expect(res["ok"]).to eq(true)
        expect(res["callback_method"]).to eq("PUT")
        expect(res["callback_path"]).to eq("/admin/users/#{another_user.id}/grant_admin.json")
        expect(res["redirect_url"]).to eq(
          "/admin/users/#{another_user.id}/#{another_user.username}",
        )
        expect(another_user.reload.admin).to eq(false)

        admin.update!(admin: false)
        put res["callback_path"], params: { second_factor_nonce: nonce }
        expect(response.status).to eq(404)
        expect(another_user.reload.admin).to eq(false)
      end

      it "does not accept backup codes" do
        Fabricate(:user_second_factor_totp, user: admin)
        Fabricate(:user_second_factor_backup, user: admin)

        put "/admin/users/#{another_user.id}/grant_admin.json", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        expect(nonce).to be_present
        expect(another_user.reload.admin).to eq(false)

        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_token: "iAmValidBackupCode",
               second_factor_method: UserSecondFactor.methods[:backup_codes],
             }
        expect(response.status).to eq(403)
        expect(another_user.reload.admin).to eq(false)
      end
    end

    shared_examples "admin grants not allowed" do
      context "with 2FA enabled" do
        before { Fabricate(:user_second_factor_totp, user: user) }

        it "prevents granting admin with a 404 response" do
          put "/admin/users/#{another_user.id}/grant_admin.json"

          expect(response.status).to eq(404)
          expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
          expect(AdminConfirmation.exists_for?(another_user.id)).to eq(false)
        end
      end

      context "with 2FA disabled" do
        it "prevents granting admin with a 404 response" do
          put "/admin/users/#{another_user.id}/grant_admin.json"

          expect(response.status).to eq(404)
          expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
          expect(AdminConfirmation.exists_for?(another_user.id)).to eq(false)
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "admin grants not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "admin grants not allowed"
    end
  end

  describe "#add_group" do
    fab!(:group)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "adds the user to the group" do
        post "/admin/users/#{user.id}/groups.json", params: { group_id: group.id }

        expect(response.status).to eq(200)
        expect(GroupUser.where(user_id: user.id, group_id: group.id).exists?).to eq(true)

        group_history = GroupHistory.last

        expect(group_history.action).to eq(GroupHistory.actions[:add_user_to_group])
        expect(group_history.acting_user).to eq(admin)
        expect(group_history.target_user).to eq(user)

        # Doing it again doesn't raise an error
        post "/admin/users/#{user.id}/groups.json", params: { group_id: group.id }

        expect(response.status).to eq(200)
      end

      it "returns not-found error when there is no group" do
        group.destroy!

        put "/admin/users/#{user.id}/groups.json", params: { group_id: group.id }

        expect(response.status).to eq(404)
      end

      it "does not allow adding users to an automatic group" do
        group.update!(automatic: true)

        expect do
          post "/admin/users/#{user.id}/groups.json", params: { group_id: group.id }
        end.to_not change { group.users.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(["You cannot modify an automatic group"])
      end
    end

    shared_examples "adding users to groups not allowed" do
      it "prevents adding user to group with a 404 response" do
        post "/admin/users/#{user.id}/groups.json", params: { group_id: group.id }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(GroupUser.where(user_id: user.id, group_id: group.id).exists?).to eq(false)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "adding users to groups not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "adding users to groups not allowed"
    end
  end

  describe "#remove_group" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "also clears the user's primary group" do
        group = Fabricate(:group, users: [user])
        user.update!(primary_group_id: group.id)
        delete "/admin/users/#{user.id}/groups/#{group.id}.json"

        expect(response.status).to eq(200)
        expect(user.reload.primary_group).to eq(nil)
      end

      it "returns not-found error when there is no group" do
        delete "/admin/users/#{user.id}/groups/9090.json"

        expect(response.status).to eq(404)
      end

      it "does not allow removing owners from an automatic group" do
        group = Fabricate(:group, users: [user], automatic: true)

        delete "/admin/users/#{user.id}/groups/#{group.id}.json"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(["You cannot modify an automatic group"])
      end
    end

    shared_examples "removing user from groups not allowed" do
      it "prevents removing user from group with a 404 response" do
        group = Fabricate(:group, users: [user])
        user.update!(primary_group_id: group.id)

        delete "/admin/users/#{user.id}/groups/#{group.id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(user.reload.primary_group).to eq(group)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "removing user from groups not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "removing user from groups not allowed"
    end
  end

  describe "#trust_level" do
    fab!(:another_user) do
      coding_horror.update!(created_at: 1.month.ago)
      coding_horror
    end

    shared_examples "trust level updates possible" do
      it "returns a 404 if the username doesn't exist" do
        put "/admin/users/123123/trust_level.json"
        expect(response.status).to eq(404)
      end

      it "upgrades the user's trust level" do
        put "/admin/users/#{another_user.id}/trust_level.json", params: { level: 2 }

        expect(response.status).to eq(200)
        another_user.reload
        expect(another_user.trust_level).to eq(2)

        expect(
          UserHistory.where(
            target_user: another_user,
            acting_user: acting_user,
            action: UserHistory.actions[:change_trust_level],
          ).count,
        ).to eq(1)
      end

      it "raises no error when demoting a user below their current trust level (locks trust level)" do
        stat = another_user.user_stat
        stat.topics_entered = SiteSetting.tl1_requires_topics_entered + 1
        stat.posts_read_count = SiteSetting.tl1_requires_read_posts + 1
        stat.time_read = SiteSetting.tl1_requires_time_spent_mins * 60
        stat.save!
        another_user.update(trust_level: TrustLevel[1])

        put "/admin/users/#{another_user.id}/trust_level.json", params: { level: TrustLevel[0] }

        expect(response.status).to eq(200)
        another_user.reload
        expect(another_user.trust_level).to eq(TrustLevel[0])
        expect(another_user.manual_locked_trust_level).to eq(TrustLevel[0])
      end
    end

    context "when logged in as an admin" do
      let(:acting_user) { admin }

      before { sign_in(admin) }

      context "when moderators_change_trust_levels setting is enabled" do
        before { SiteSetting.moderators_change_trust_levels = true }

        include_examples "trust level updates possible"
      end

      context "when moderators_change_trust_levels setting is disabled" do
        before { SiteSetting.moderators_change_trust_levels = false }

        include_examples "trust level updates possible"
      end
    end

    context "when logged in as a moderator" do
      let(:acting_user) { moderator }

      before { sign_in(moderator) }

      context "when moderators_change_trust_levels setting is enabled" do
        before { SiteSetting.moderators_change_trust_levels = true }

        include_examples "trust level updates possible"

        it "prevents changing or locking a staff user's trust level" do
          another_admin.update!(trust_level: TrustLevel[4], manual_locked_trust_level: nil)

          put "/admin/users/#{another_admin.id}/trust_level.json", params: { level: TrustLevel[0] }

          trust_level_status = response.status
          trust_level_errors = response.parsed_body["errors"]
          trust_level = another_admin.reload.trust_level

          another_admin.update!(trust_level: TrustLevel[4], manual_locked_trust_level: nil)

          put "/admin/users/#{another_admin.id}/trust_level_lock.json", params: { locked: "true" }

          trust_level_lock_status = response.status
          trust_level_lock_errors = response.parsed_body["errors"] if response.body.present?
          manual_locked_trust_level = another_admin.reload.manual_locked_trust_level

          aggregate_failures do
            expect(trust_level_status).to eq(422)
            expect(trust_level_errors).to be_present
            expect(trust_level).to eq(TrustLevel[4])
            expect(trust_level_lock_status).to eq(403)
            expect(trust_level_lock_errors).to be_present
            expect(manual_locked_trust_level).to eq(nil)
          end
        end
      end

      context "when moderators_change_trust_levels setting is disabled" do
        before { SiteSetting.moderators_change_trust_levels = false }

        it "prevents updates to trust level with a 422 response" do
          another_user.update!(trust_level: TrustLevel[1])
          put "/admin/users/#{another_user.id}/trust_level.json", params: { level: TrustLevel[0] }

          expect(response.status).to eq(422)
          expect(another_user.reload.trust_level).to eq(TrustLevel[1])
        end
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents updates trust level with a 404 response" do
        put "/admin/users/#{another_user.id}/trust_level.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#grant_moderation" do
    fab!(:another_user) { coding_horror }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns a 404 if the username doesn't exist" do
        put "/admin/users/123123/grant_moderation.json"
        expect(response.status).to eq(404)
      end

      it "updates the moderator flag" do
        expect_enqueued_with(
          job: :send_system_message,
          args: {
            user_id: another_user.id,
            message_type: "welcome_staff",
            message_options: {
              role: :moderator,
            },
          },
        ) { put "/admin/users/#{another_user.id}/grant_moderation.json" }

        expect(response.status).to eq(200)
        another_user.reload
        expect(another_user.moderator).to eq(true)

        expect(response.parsed_body["can_be_merged"]).to eq(false)
        expect(response.parsed_body["can_be_anonymized"]).to eq(false)
      end
    end

    shared_examples "moderator access grant not allowed" do
      it "prevents granting moderation rights to user with a 404 response" do
        put "/admin/users/#{another_user.id}/grant_moderation.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "moderator access grant not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "moderator access grant not allowed"
    end
  end

  describe "#revoke_moderation" do
    fab!(:another_moderator, :moderator)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "updates the moderator flag" do
        put "/admin/users/#{another_moderator.id}/revoke_moderation.json"
        expect(response.status).to eq(200)
        another_moderator.reload
        expect(another_moderator.moderator).to eq(false)

        expect(response.parsed_body["can_be_merged"]).to eq(true)
        expect(response.parsed_body["can_be_anonymized"]).to eq(true)
      end
    end

    shared_examples "moderator access revocation not allowed" do
      it "prevents revocation of moderator access with a 404 response" do
        put "/admin/users/#{another_moderator.id}/revoke_moderation.json"

        another_moderator.reload
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(another_moderator.moderator).to eq(true)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "moderator access revocation not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "moderator access revocation not allowed"
    end
  end

  describe "#primary_group" do
    fab!(:group)
    fab!(:another_user) { coding_horror }
    fab!(:another_group) { Fabricate(:group, title: "New") }

    shared_examples "primary group updates possible" do
      it "returns a 404 if the user doesn't exist" do
        put "/admin/users/123123/primary_group.json"
        expect(response.status).to eq(404)
      end

      it "changes the user's primary group" do
        group.add(another_user)
        put "/admin/users/#{another_user.id}/primary_group.json",
            params: {
              primary_group_id: group.id,
            }

        expect(response.status).to eq(200)
        another_user.reload
        expect(another_user.primary_group_id).to eq(group.id)
      end

      it "doesn't change primary group if they aren't a member of the group" do
        put "/admin/users/#{another_user.id}/primary_group.json",
            params: {
              primary_group_id: group.id,
            }

        expect(response.status).to eq(200)
        another_user.reload
        expect(another_user.primary_group_id).to eq(nil)
      end

      it "removes the user's primary group and matching title" do
        group.update!(primary_group: true, title: "Group title")
        group.add(another_user)
        expect(another_user.reload.primary_group_id).to eq(group.id)

        put "/admin/users/#{another_user.id}/primary_group.json", params: { primary_group_id: "" }

        expect(response.status).to eq(200)
        another_user.reload
        expect(another_user.primary_group_id).to eq(nil)
        expect(another_user.title).to eq(nil)
      end

      it "allows clearing an already empty primary group" do
        put "/admin/users/#{another_user.id}/primary_group.json", params: { primary_group_id: "" }

        expect(response.status).to eq(200)
        expect(another_user.reload.primary_group_id).to eq(nil)
      end

      it "updates user's title when it matches the previous primary group title" do
        group.update_columns(primary_group: true, title: "Previous")
        group.add(another_user)
        another_group.add(another_user)

        expect(another_user.reload.title).to eq("Previous")

        put "/admin/users/#{another_user.id}/primary_group.json",
            params: {
              primary_group_id: another_group.id,
            }

        another_user.reload
        expect(response.status).to eq(200)
        expect(another_user.primary_group_id).to eq(another_group.id)
        expect(another_user.title).to eq("New")
      end

      it "doesn't update user's title when it does not match the previous primary group title" do
        another_user.update_columns(title: "Different")
        group.update_columns(primary_group: true, title: "Previous")
        another_group.add(another_user)
        group.add(another_user)

        expect(another_user.reload.title).to eq("Different")

        put "/admin/users/#{another_user.id}/primary_group.json",
            params: {
              primary_group_id: another_group.id,
            }

        another_user.reload
        expect(response.status).to eq(200)
        expect(another_user.primary_group_id).to eq(another_group.id)
        expect(another_user.title).to eq("Different")
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "primary group updates possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      context "when moderators_manage_groups site setting is enabled" do
        before { SiteSetting.moderators_manage_groups = true }

        include_examples "primary group updates possible"
      end

      context "when moderators_manage_groups site setting is disabled" do
        before { SiteSetting.moderators_manage_groups = false }

        it "preserves the primary group and title when the moderator cannot manage the group" do
          group.update!(primary_group: true, title: "Group title")
          group.add(another_user)
          expect(another_user.reload.primary_group_id).to eq(group.id)
          expect(another_user.title).to eq(group.title)

          put "/admin/users/#{another_user.id}/primary_group.json", params: { primary_group_id: "" }

          expect(another_user.reload.primary_group_id).to eq(group.id)
          expect(another_user.title).to eq(group.title)
          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        end

        it "allows a moderator who owns the group to remove it as primary group" do
          group.update!(primary_group: true)
          group.add(another_user)
          group.add_owner(moderator)

          put "/admin/users/#{another_user.id}/primary_group.json", params: { primary_group_id: "" }

          expect(response.status).to eq(200)
          expect(another_user.reload.primary_group_id).to eq(nil)
        end

        it "prevents setting primary group with a 403 response" do
          group.add(another_user)
          put "/admin/users/#{another_user.id}/primary_group.json",
              params: {
                primary_group_id: group.id,
              }

          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
          another_user.reload
          expect(another_user.primary_group_id).to eq(nil)
        end
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents setting primary group with a 404 response" do
        group.add(another_user)
        put "/admin/users/#{another_user.id}/primary_group.json",
            params: {
              primary_group_id: group.id,
            }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        another_user.reload
        expect(another_user.primary_group_id).to eq(nil)
      end
    end
  end

  describe "#destroy" do
    fab!(:delete_me) { Fabricate(:user, refresh_auto_groups: true) }

    shared_examples "user deletion possible" do
      it "returns a 403 if the user doesn't exist" do
        delete "/admin/users/123123drink.json"
        expect(response.status).to eq(403)
      end

      context "when user has post" do
        let(:topic) { Fabricate(:topic, user: delete_me) }
        let!(:post) { Fabricate(:post, topic: topic, user: delete_me) }

        it "returns an api response that the user can't be deleted because it has posts" do
          post_count = delete_me.posts.joins(:topic).count
          delete_me_topic = Fabricate(:topic)
          Fabricate(:post, topic: delete_me_topic, user: delete_me)
          PostDestroyer.new(admin, delete_me_topic.first_post, context: "Deleted by admin").destroy

          delete "/admin/users/#{delete_me.id}.json"
          expect(response.status).to eq(403)
          json = response.parsed_body
          expect(json["deleted"]).to eq(false)
          expect(json["message"]).to eq(
            I18n.t("user.cannot_delete_has_posts", username: delete_me.username, count: post_count),
          )
        end

        it "doesn't return an error if delete_posts == true" do
          delete "/admin/users/#{delete_me.id}.json", params: { delete_posts: true }
          expect(response.status).to eq(200)
          expect(Post.where(id: post.id).count).to eq(0)
          expect(Topic.where(id: topic.id).count).to eq(0)
          expect(User.where(id: delete_me.id).count).to eq(0)
        end

        context "when user has reviewable flagged post which was handled" do
          let!(:reviewable) do
            Fabricate(
              :reviewable_flagged_post,
              created_by: admin,
              target_created_by: delete_me,
              target: post,
              topic: topic,
              status: 4,
            )
          end

          it "deletes the user record" do
            delete "/admin/users/#{delete_me.id}.json",
                   params: {
                     delete_posts: true,
                     delete_as_spammer: true,
                   }
            expect(response.status).to eq(200)
            expect(User.where(id: delete_me.id).count).to eq(0)
          end
        end
      end

      it "blocks the e-mail if block_email param is is true" do
        user_emails = delete_me.user_emails.pluck(:email)

        delete "/admin/users/#{delete_me.id}.json", params: { block_email: true }
        expect(response.status).to eq(200)
        expect(ScreenedEmail.exists?(email: user_emails)).to eq(true)
      end

      it "does not block the e-mails if block_email param is is false" do
        user_emails = delete_me.user_emails.pluck(:email)

        delete "/admin/users/#{delete_me.id}.json", params: { block_email: false }
        expect(response.status).to eq(200)
        expect(ScreenedEmail.exists?(email: user_emails)).to eq(false)
      end

      it "does not block the e-mails by default" do
        user_emails = delete_me.user_emails.pluck(:email)

        delete "/admin/users/#{delete_me.id}.json"
        expect(response.status).to eq(200)
        expect(ScreenedEmail.exists?(email: user_emails)).to eq(false)
      end

      it "blocks the ip address if block_ip param is true" do
        ip_address = delete_me.ip_address

        delete "/admin/users/#{delete_me.id}.json", params: { block_ip: true }
        expect(response.status).to eq(200)
        expect(ScreenedIpAddress.exists?(ip_address: ip_address)).to eq(true)
      end

      it "does not block the ip address if block_ip param is false" do
        ip_address = delete_me.ip_address

        delete "/admin/users/#{delete_me.id}.json", params: { block_ip: false }
        expect(response.status).to eq(200)
        expect(ScreenedIpAddress.exists?(ip_address: ip_address)).to eq(false)
      end

      it "does not block the ip address by default" do
        ip_address = delete_me.ip_address

        delete "/admin/users/#{delete_me.id}.json"
        expect(response.status).to eq(200)
        expect(ScreenedIpAddress.exists?(ip_address: ip_address)).to eq(false)
      end

      context "with param block_url" do
        fab!(:linked_post) { Fabricate(:post_with_external_links, user: delete_me) }

        before do
          TopicLink.extract_from(linked_post)

          @urls =
            TopicLink
              .where(user: delete_me, internal: false)
              .pluck(:url)
              .map { |url| ScreenedUrl.normalize_url(url) }
        end

        it "blocks the urls if block_url param is true" do
          delete "/admin/users/#{delete_me.id}.json",
                 params: {
                   delete_posts: true,
                   block_urls: true,
                 }
          expect(response.status).to eq(200)
          expect(ScreenedUrl.exists?(url: @urls)).to eq(true)
        end

        it "does not block the urls if block_url param is false" do
          delete "/admin/users/#{delete_me.id}.json",
                 params: {
                   delete_posts: true,
                   block_urls: false,
                 }
          expect(response.status).to eq(200)
          expect(ScreenedUrl.exists?(url: @urls)).to eq(false)
        end

        it "does not block the urls by default" do
          delete "/admin/users/#{delete_me.id}.json", params: { delete_posts: true }
          expect(response.status).to eq(200)
          expect(ScreenedUrl.exists?(url: @urls)).to eq(false)
        end
      end

      it "deletes the user record" do
        delete "/admin/users/#{delete_me.id}.json"
        expect(response.status).to eq(200)
        expect(User.where(id: delete_me.id).count).to eq(0)
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "user deletion possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "user deletion possible"

      it "prevents deleting another moderator" do
        target_moderator = Fabricate(:moderator)

        delete "/admin/users/#{target_moderator.id}.json"

        expect(User.exists?(target_moderator.id)).to eq(true)
        expect(response).to be_forbidden
        expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents deleting user with a 404 response" do
        delete "/admin/users/#{delete_me.id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(User.where(id: delete_me.id).count).to eq(1)
      end
    end
  end

  describe "#destroy_bulk" do
    fab!(:deleted_users) { Fabricate.times(3, :user) }

    shared_examples "bulk user deletion possible" do
      before { sign_in(current_user) }

      it "can delete multiple users" do
        delete "/admin/users/destroy-bulk.json", params: { user_ids: deleted_users.map(&:id) }
        expect(response.status).to eq(200)
        expect(User.where(id: deleted_users.map(&:id)).count).to eq(0)
      end

      it "responds with 404 when sending non-existent user ids" do
        delete "/admin/users/destroy-bulk.json", params: { user_ids: [0] }

        expect(response.status).to eq(404)
      end

      it "doesn't allow deleting a user that can't be deleted" do
        deleted_users[0].update!(admin: true)

        delete "/admin/users/destroy-bulk.json", params: { user_ids: deleted_users.map(&:id) }
        expect(response.status).to eq(403)
        expect(User.where(id: deleted_users.map(&:id)).count).to eq(3)
      end

      it "doesn't accept more than 100 user ids" do
        delete "/admin/users/destroy-bulk.json",
               params: {
                 user_ids: deleted_users.map(&:id) + (1..101).to_a,
               }
        expect(response.status).to eq(400)
        expect(User.where(id: deleted_users.map(&:id)).count).to eq(3)
      end

      it "doesn't fail when a user id doesn't exist" do
        user_id = (User.unscoped.maximum(:id) || 0) + 1
        delete "/admin/users/destroy-bulk.json",
               params: {
                 user_ids: deleted_users.map(&:id).push(user_id),
               }
        expect(response.status).to eq(200)
        expect(User.where(id: deleted_users.map(&:id)).count).to eq(0)
      end

      it "blocks emails and IPs of deleted users if block_ip_and_email is true" do
        current_user.update!(ip_address: IPAddr.new("127.189.34.11"))
        deleted_users[0].update!(ip_address: IPAddr.new("127.189.34.11"))
        deleted_users[1].update!(ip_address: IPAddr.new("249.21.44.3"))
        deleted_users[2].update!(ip_address: IPAddr.new("3.1.22.88"))

        expect do
          delete "/admin/users/destroy-bulk.json",
                 params: {
                   user_ids: deleted_users.map(&:id),
                   block_ip_and_email: true,
                 }
        end.to change {
          ScreenedIpAddress.where(action_type: ScreenedIpAddress.actions[:block]).count
        }.by(2).and change {
                ScreenedEmail.where(action_type: ScreenedEmail.actions[:block]).count
              }.by(3)

        expect(
          ScreenedIpAddress.exists?(
            ip_address: "249.21.44.3",
            action_type: ScreenedIpAddress.actions[:block],
          ),
        ).to be_truthy
        expect(
          ScreenedIpAddress.exists?(
            ip_address: "3.1.22.88",
            action_type: ScreenedIpAddress.actions[:block],
          ),
        ).to be_truthy
        expect(ScreenedIpAddress.exists?(ip_address: current_user.ip_address)).to be_falsey

        expect(
          ScreenedEmail.exists?(
            email: deleted_users[0].email,
            action_type: ScreenedEmail.actions[:block],
          ),
        ).to be_truthy
        expect(
          ScreenedEmail.exists?(
            email: deleted_users[1].email,
            action_type: ScreenedEmail.actions[:block],
          ),
        ).to be_truthy
        expect(
          ScreenedEmail.exists?(
            email: deleted_users[2].email,
            action_type: ScreenedEmail.actions[:block],
          ),
        ).to be_truthy
        expect(response.status).to eq(200)
        expect(User.where(id: deleted_users.map(&:id)).count).to eq(0)
      end

      it "doesn't block emails and IPs of deleted users if block_ip_and_email is false" do
        expect do
          delete "/admin/users/destroy-bulk.json",
                 params: {
                   user_ids: deleted_users.map(&:id),
                   block_ip_and_email: false,
                 }
        end.to not_change {
          ScreenedIpAddress.where(action_type: ScreenedIpAddress.actions[:block]).count
        }.and not_change { ScreenedEmail.where(action_type: ScreenedEmail.actions[:block]).count }
        expect(response.status).to eq(200)
        expect(User.where(id: deleted_users.map(&:id)).count).to eq(0)
      end
    end

    context "when logged in as an admin" do
      include_examples "bulk user deletion possible" do
        let(:current_user) { admin }
      end
    end

    context "when logged in as a moderator" do
      include_examples "bulk user deletion possible" do
        let(:current_user) { moderator }
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "responds with a 404 and doesn't delete users" do
        delete "/admin/users/destroy-bulk.json", params: { user_ids: deleted_users.map(&:id) }
        expect(response.status).to eq(404)
        expect(User.where(id: deleted_users.map(&:id)).count).to eq(3)
      end
    end
  end

  describe "#suspend_bulk" do
    fab!(:suspended_users) { Fabricate.times(3, :user) }

    let(:suspend_params) do
      { user_ids: suspended_users.map(&:id), reason: "spam wave", suspend_until: 1.year.from_now }
    end

    def suspended_count
      User.where(id: suspended_users.map(&:id)).where.not(suspended_till: nil).count
    end

    shared_examples "bulk user suspension possible" do
      before { sign_in(current_user) }

      it "can suspend multiple users" do
        put "/admin/users/suspend-bulk.json", params: suspend_params
        expect(response.status).to eq(200)
        expect(suspended_count).to eq(3)
      end

      it "responds with 404 when sending non-existent user ids" do
        put "/admin/users/suspend-bulk.json",
            params: {
              user_ids: [0],
              reason: "spam wave",
              suspend_until: 1.year.from_now,
            }
        expect(response.status).to eq(404)
      end

      it "responds with 400 when no reason is provided" do
        put "/admin/users/suspend-bulk.json",
            params: {
              user_ids: suspended_users.map(&:id),
              suspend_until: 1.year.from_now,
            }
        expect(response.status).to eq(400)
        expect(suspended_count).to eq(0)
      end

      it "doesn't allow suspending a user that can't be suspended" do
        suspended_users[0].update!(admin: true)

        put "/admin/users/suspend-bulk.json", params: suspend_params
        expect(response.status).to eq(403)
        expect(suspended_count).to eq(0)
      end

      it "doesn't accept more than 100 user ids" do
        put "/admin/users/suspend-bulk.json",
            params: suspend_params.merge(user_ids: suspended_users.map(&:id) + (1..101).to_a)
        expect(response.status).to eq(400)
        expect(suspended_count).to eq(0)
      end

      it "doesn't re-suspend an already-suspended user" do
        UserSuspender.new(
          suspended_users[0],
          suspended_till: 1.year.from_now,
          reason: "spam",
          by_user: current_user,
        ).suspend

        put "/admin/users/suspend-bulk.json", params: suspend_params
        expect(response.status).to eq(403)
        expect(suspended_count).to eq(1)
      end
    end

    context "when logged in as an admin" do
      include_examples "bulk user suspension possible" do
        let(:current_user) { admin }
      end

      it "localizes permanent suspension emails for each recipient" do
        SiteSetting.allowed_user_locales = "all"
        user.update!(locale: "de")
        other_user = Fabricate(:user, locale: "en")
        enable_dsa_reporting

        put "/admin/users/suspend-bulk.json",
            params: {
              user_ids: [user.id, other_user.id],
              reason_key: "combative",
              suspend_until: 101.years.from_now,
            }

        expect(response).to have_http_status(:ok)
        Jobs::CriticalUserEmail.drain

        emails = ActionMailer::Base.deliveries.index_by { |email| email.to.sole }
        [user, other_user].each do |recipient|
          reason = I18n.t("admin_js.admin.user.suspend_reasons.combative", locale: recipient.locale)
          expect(emails.fetch(recipient.email).text_part.body.decoded).to include(reason)
        end
      end
    end

    context "when logged in as a moderator" do
      include_examples "bulk user suspension possible" do
        let(:current_user) { moderator }
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "responds with a 404 and doesn't suspend users" do
        put "/admin/users/suspend-bulk.json", params: suspend_params
        expect(response.status).to eq(404)
        expect(suspended_count).to eq(0)
      end
    end
  end

  describe "#activate" do
    fab!(:reg_user, :inactive_user)

    shared_examples "user activation possible" do
      it "returns success" do
        put "/admin/users/#{reg_user.id}/activate.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["success"]).to eq("OK")
        reg_user.reload
        expect(reg_user.active).to eq(true)
      end

      it "confirms email even when the tokens are expired" do
        reg_user.email_tokens.update_all(confirmed: false, expired: true)

        reg_user.reload
        expect(reg_user.email_confirmed?).to eq(false)

        put "/admin/users/#{reg_user.id}/activate.json"
        expect(response.status).to eq(200)

        reg_user.reload
        expect(reg_user.email_confirmed?).to eq(true)
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "user activation possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "user activation possible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents activation of user with a 404 response" do
        put "/admin/users/#{reg_user.id}/activate.json"

        reg_user.reload
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(reg_user.active).to eq(false)
      end
    end

    context "when the user has a configured developer email" do
      fab!(:developer_user) do
        Fabricate(:inactive_user, username: "dev_account", email: "dev@example.com")
      end
      fab!(:email_domain_group) do
        Fabricate(:group, automatic_membership_email_domains: "example.com")
      end

      before { Rails.configuration.stubs(:developer_emails).returns(["dev@example.com"]) }

      it "prevents a moderator from activating the account" do
        sign_in(moderator)

        put "/admin/users/#{developer_user.id}/activate.json"

        expect(response.status).to eq(403)
        expect(developer_user.reload).not_to be_active
        expect(developer_user.email_tokens.where(confirmed: true)).to be_empty
        expect(email_domain_group.users.reload).not_to include(developer_user)
      end

      it "prevents an admin from activating the account" do
        sign_in(admin)

        put "/admin/users/#{developer_user.id}/activate.json"

        expect(response.status).to eq(403)
        expect(developer_user.reload).not_to be_active
        expect(developer_user.email_tokens.where(confirmed: true)).to be_empty
        expect(email_domain_group.users.reload).not_to include(developer_user)
      end
    end
  end

  describe "#deactivate" do
    fab!(:reg_user, :active_user)

    shared_examples "user deactivation possible" do
      it "returns success" do
        put "/admin/users/#{reg_user.id}/deactivate.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["success"]).to eq("OK")
        reg_user.reload
        expect(reg_user.active).to eq(false)
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "user deactivation possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "user deactivation possible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents deactivation of user with a 404 response" do
        put "/admin/users/#{reg_user.id}/deactivate.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        reg_user.reload
        expect(reg_user.active).to eq(true)
      end
    end
  end

  describe "#log_out" do
    fab!(:reg_user, :user)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns success" do
        post "/admin/users/#{reg_user.id}/log_out.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["success"]).to eq("OK")
      end

      it "returns 404 when user_id does not exist" do
        post "/admin/users/123123drink/log_out.json"
        expect(response.status).to eq(404)
      end
    end

    shared_examples "user log out not allowed" do
      it "prevents logging out of user with a 404 response" do
        post "/admin/users/#{reg_user.id}/log_out.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "user log out not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "user log out not allowed"
    end
  end

  describe "#silence" do
    fab!(:reg_user, :user)
    fab!(:other_user, :user)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns a 404 if the user doesn't exist" do
        put "/admin/users/123123/silence.json"
        expect(response.status).to eq(404)
      end

      it "doesn't allow silencing another admin" do
        put "/admin/users/#{another_admin.id}/silence.json",
            params: {
              reason: "because reasons",
              silenced_till: 6.hours.from_now,
            }
        expect(response.status).to eq(403)
        expect(another_admin.reload).to_not be_silenced
      end

      it "doesn't allow silencing another admin via other_user_ids" do
        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              other_user_ids: [another_admin.id],
              reason: "because reasons",
              silenced_till: 6.hours.from_now,
            }
        expect(response.status).to eq(403)
        expect(another_admin.reload).to_not be_silenced
        expect(reg_user.reload).to_not be_silenced
      end

      it "punishes the user for spamming" do
        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              reason: "because reasons",
              silenced_till: 7.hours.from_now,
            }
        expect(response.status).to eq(200)
        reg_user.reload
        expect(reg_user).to be_silenced
        expect(reg_user.silenced_record).to be_present
      end

      it "can have an associated post" do
        silence_post = Fabricate(:post, user: reg_user)

        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              reason: "because reasons",
              silenced_till: 7.hours.from_now,
              post_id: silence_post.id,
              post_action: "edit",
              post_edit: "this is the new contents for the post",
            }
        expect(response.status).to eq(200)

        silence_post.reload
        expect(silence_post.raw).to eq("this is the new contents for the post")

        log =
          UserHistory.where(
            target_user_id: reg_user.id,
            action: UserHistory.actions[:silence_user],
          ).first
        expect(log).to be_present
        expect(log.post_id).to eq(silence_post.id)

        reg_user.reload
        expect(reg_user).to be_silenced
      end

      it "sets the provided duration" do
        future_date = 1.month.from_now.to_date
        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              reason: "because reasons",
              silenced_till: future_date,
            }

        expect(response.status).to eq(200)
        reg_user.reload
        expect(reg_user).to be_silenced
        expect(reg_user.silenced_till).to eq(future_date)
      end

      it "includes the moderator’s message in the silenced user’s inbox notice" do
        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              reason: "Spam",
              silenced_till: 1.day.from_now,
              message: "Please stop posting referral links.",
            }

        expect(response).to have_http_status(:ok)
        notice = Topic.private_messages_for_user(reg_user).sole.first_post
        expect(notice.raw).to include("Please stop posting referral links.")
      end

      it "localizes the preset reason for each silenced user's inbox notice" do
        SiteSetting.allowed_user_locales = "all"
        reg_user.update!(locale: "de")
        other_user.update!(locale: "en")
        message = "Please follow the community guidelines."

        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              reason_key: "combative",
              silenced_till: 1.day.from_now,
              other_user_ids: [other_user.id],
              message:,
            }

        expect(response).to have_http_status(:ok)
        [reg_user, other_user].each do |recipient|
          reason = I18n.t("admin_js.admin.user.suspend_reasons.combative", locale: recipient.locale)
          notice = Topic.private_messages_for_user(recipient).sole.first_post
          expect(notice.raw).to include("#{reason}\n\n#{message}")
        end
      end

      it "checks if user is silenced" do
        put "/admin/users/#{user.id}/silence.json",
            params: {
              silenced_till: 5.hours.from_now,
              reason: "because I said so",
            }

        put "/admin/users/#{user.id}/silence.json",
            params: {
              silenced_till: 5.hours.from_now,
              reason: "because I said so too",
            }

        expect(response.status).to eq(409)
        expect(response.parsed_body["message"]).to eq(
          I18n.t(
            "user.already_silenced",
            staff: admin.username,
            time_ago:
              AgeWords.time_ago_in_words(
                user.silenced_record.created_at,
                true,
                scope: :"datetime.distance_in_words_verbose",
              ),
          ),
        )
      end

      it "can silence multiple users" do
        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              reason: "because I want to",
              silenced_till: 14.hours.from_now,
              other_user_ids: [other_user.id],
            }
        expect(response.status).to eq(200)
        expect(reg_user.reload).to be_silenced
        expect(other_user.reload).to be_silenced
      end

      it "fails the request if the reason is too long" do
        expect(user).not_to be_silenced
        put "/admin/users/#{user.id}/silence.json",
            params: {
              reason: "x" * 301,
              silenced_till: 5.hours.from_now,
            }
        expect(response.status).to eq(400)
        user.reload
        expect(user).not_to be_suspended
      end

      it "fails the request if other_user_ids is too big" do
        another_user = Fabricate(:user)
        other_user_ids = [another_user.id]
        other_user_ids.push(*(1..304).to_a)

        put "/admin/users/#{user.id}/silence.json",
            params: {
              reason: "because I said so",
              silenced_till: 5.hours.from_now,
              other_user_ids:,
            }

        expect(response.status).to eq(400)

        user.reload
        expect(user).not_to be_silenced

        another_user.reload
        expect(another_user).not_to be_silenced
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "silences user" do
        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              reason: "cuz I wanna",
              silenced_till: 66.hours.from_now,
            }

        expect(response.status).to eq(200)
        reg_user.reload
        expect(reg_user).to be_silenced
        expect(reg_user.silenced_record).to be_present
      end

      it "doesn't allow silencing another admin" do
        put "/admin/users/#{another_admin.id}/silence.json",
            params: {
              reason: "because reasons",
              silenced_till: 3.hours.from_now,
            }
        expect(response.status).to eq(403)
        expect(another_admin.reload).to_not be_silenced
      end

      it "doesn't allow silencing another admin via other_user_ids" do
        put "/admin/users/#{reg_user.id}/silence.json",
            params: {
              other_user_ids: [another_admin.id],
              reason: "because reasons",
              silenced_till: 3.hours.from_now,
            }

        expect(response.status).to eq(403)
        expect(another_admin.reload).to_not be_silenced
        expect(reg_user.reload).to_not be_silenced
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents  silencing user with a 404 response" do
        put "/admin/users/#{reg_user.id}/silence.json"

        reg_user.reload
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(reg_user).not_to be_silenced
      end
    end
  end

  describe "#unsilence" do
    fab!(:reg_user) { Fabricate(:user, silenced_till: 10.years.from_now) }

    shared_examples "unsilencing user possible" do
      it "returns a 403 if the user doesn't exist" do
        put "/admin/users/123123/unsilence.json"
        expect(response.status).to eq(404)
      end

      it "unsilences the user" do
        put "/admin/users/#{reg_user.id}/unsilence.json"
        expect(response.status).to eq(200)
        reg_user.reload
        expect(reg_user.silenced?).to eq(false)
        log =
          UserHistory.where(
            target_user_id: reg_user.id,
            action: UserHistory.actions[:unsilence_user],
          ).first
        expect(log).to be_present
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "unsilencing user possible"

      it "does not send the unsilence PM on behalf of a non-staff account holding a stale site_contact_username" do
        non_staff = Fabricate(:user, username: "helpdesk")
        SiteSetting.site_contact_username = non_staff.username

        put "/admin/users/#{reg_user.id}/unsilence.json"
        expect(response.status).to eq(200)

        reg_user.reload
        expect(reg_user.silenced?).to eq(false)

        pm = Topic.private_messages_for_user(reg_user).sole
        expect(pm.user).to be_staff
        expect(pm.user).not_to eq(non_staff)
        expect(pm.allowed_users).not_to include(non_staff)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "unsilencing user possible"

      it "prevents unsilencing a staff user" do
        silenced_admin = Fabricate(:admin, silenced_till: 10.years.from_now)
        silenced_mod = Fabricate(:moderator, silenced_till: 10.years.from_now)

        put "/admin/users/#{silenced_admin.id}/unsilence.json"
        expect(response.status).to eq(403)
        expect(silenced_admin.reload).to be_silenced

        put "/admin/users/#{silenced_mod.id}/unsilence.json"
        expect(response.status).to eq(403)
        expect(silenced_mod.reload).to be_silenced
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents unsilencing user with a 404 response" do
        put "/admin/users/#{reg_user.id}/unsilence.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#ip_info" do
    shared_examples "IP info retrieval possible" do
      it "retrieves IP info" do
        ip = "81.2.69.142"

        DiscourseIpInfo.open_db(Rails.root.join("spec/fixtures/mmdb").to_s)
        Resolv::DNS.any_instance.stubs(:getname).with(ip).returns("ip-81-2-69-142.example.com")

        get "/admin/users/ip-info.json", params: { ip: ip }
        expect(response.status).to eq(200)
        expect(response.parsed_body.symbolize_keys).to eq(
          city: "London",
          country: "United Kingdom",
          country_code: "GB",
          geoname_ids: [6_255_148, 2_635_167, 2_643_743, 6_269_131],
          hostname: "ip-81-2-69-142.example.com",
          location: "London, England, United Kingdom",
          region: "England",
          latitude: 51.5142,
          longitude: -0.0931,
        )
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "IP info retrieval possible"

      it "returns IP info without hostname when reverse DNS is interrupted" do
        ip = "81.2.69.142"

        DiscourseIpInfo.open_db(Rails.root.join("spec/fixtures/mmdb").to_s)
        Resolv::DNS.any_instance.stubs(:getname).with(ip).raises(Timeout::Error)

        get "/admin/users/ip-info.json", params: { ip: ip }

        expect(response.status).to eq(200)
        expect(response.parsed_body.symbolize_keys).to eq(
          city: "London",
          country: "United Kingdom",
          country_code: "GB",
          geoname_ids: [6_255_148, 2_635_167, 2_643_743, 6_269_131],
          location: "London, England, United Kingdom",
          region: "England",
          latitude: 51.5142,
          longitude: -0.0931,
        )
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "IP info retrieval possible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents retrieval of IP info with a 404 response" do
        ip = "81.2.69.142"

        DiscourseIpInfo.open_db(Rails.root.join("spec/fixtures/mmdb").to_s)
        Resolv::DNS.any_instance.stubs(:getname).with(ip).returns("ip-81-2-69-142.example.com")

        get "/admin/users/ip-info.json", params: { ip: ip }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#total_other_accounts_with_same_ip" do
    shared_examples "counting other accounts with same ip possible" do
      it "returns the count for a user" do
        target_user = Fabricate(:user, ip_address: "42.42.42.42")
        Fabricate(:user, ip_address: "42.42.42.42")
        Fabricate(:user, ip_address: "42.42.42.42")

        get "/admin/users/total-others-with-same-ip.json",
            params: {
              user_id: target_user.id,
              exclude: target_user.id,
              order: "trust_level DESC",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["total"]).to eq(2)
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "counting other accounts with same ip possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "counting other accounts with same ip possible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "denies access with a 404 response" do
        target_user = Fabricate(:user, ip_address: "42.42.42.42")

        get "/admin/users/total-others-with-same-ip.json",
            params: {
              user_id: target_user.id,
              exclude: target_user.id,
              order: "trust_level DESC",
            }

        expect(response.status).to eq(404)
      end
    end
  end

  describe "#delete_other_accounts_with_same_ip" do
    shared_examples "deleting other accounts with same ip possible" do
      it "deletes other accounts with the same IP while preserving the target user" do
        target_user = Fabricate(:user, ip_address: "42.42.42.42")
        user_a = Fabricate(:user, ip_address: "42.42.42.42")
        user_b = Fabricate(:user, ip_address: "42.42.42.42")

        delete "/admin/users/delete-others-with-same-ip.json",
               params: {
                 user_id: target_user.id,
                 exclude: target_user.id,
                 order: "trust_level DESC",
               }
        expect(response.status).to eq(200)
        expect(User.exists?(target_user.id)).to eq(true)
        expect(User.exists?(user_a.id)).to eq(false)
        expect(User.exists?(user_b.id)).to eq(false)
      end

      it "does not delete the target user when exclude is tampered with" do
        target_user = Fabricate(:user, ip_address: "42.42.42.42")
        other_user = Fabricate(:user, ip_address: "42.42.42.42")

        delete "/admin/users/delete-others-with-same-ip.json",
               params: {
                 user_id: target_user.id,
                 exclude: other_user.id,
                 filter: target_user.ip_address,
                 ip: target_user.ip_address,
                 order: "trust_level DESC",
               }

        expect(response.status).to eq(200)
        expect(User.exists?(target_user.id)).to eq(true)
        expect(User.exists?(other_user.id)).to eq(false)
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "deleting other accounts with same ip possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "deleting other accounts with same ip possible"

      it "does not reveal the IP address in the staff log context without IP viewing permission" do
        SiteSetting.moderators_view_ips = false
        ip_address = "42.42.42.42"
        target_user = Fabricate(:user, ip_address: ip_address)
        Fabricate(:user, ip_address: ip_address)

        delete "/admin/users/delete-others-with-same-ip.json",
               params: {
                 user_id: target_user.id,
                 exclude: target_user.id,
                 order: "trust_level DESC",
               }

        expect(response.status).to eq(200)

        histories =
          UserHistory.where(action: UserHistory.actions[:delete_user], acting_user_id: moderator.id)
        contexts = histories.pluck(:context)

        expect(histories).to be_exists
        expect(contexts).to all(include(target_user.username))
        expect(contexts).to all(exclude(ip_address))
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents deletion of other accounts with same ip with a 404 response" do
        target_user = Fabricate(:user, ip_address: "42.42.42.42")
        user_a = Fabricate(:user, ip_address: "42.42.42.42")
        user_b = Fabricate(:user, ip_address: "42.42.42.42")

        delete "/admin/users/delete-others-with-same-ip.json",
               params: {
                 user_id: target_user.id,
                 exclude: target_user.id,
                 order: "trust_level DESC",
               }
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(User.exists?(user_a.id)).to eq(true)
        expect(User.exists?(user_b.id)).to eq(true)
      end
    end
  end

  describe "#sync_sso" do
    let(:sso) { DiscourseConnectBase.new }
    let(:sso_secret) { "sso secret" }

    before do
      SiteSetting.email_editable = false
      SiteSetting.discourse_connect_url = "https://www.example.com/sso"
      SiteSetting.discourse_connect_secret = sso_secret
      SiteSetting.enable_discourse_connect = true
      SiteSetting.auth_overrides_email = true
      SiteSetting.auth_overrides_name = true
      SiteSetting.auth_overrides_username = true
      sso.sso_secret = sso_secret
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "can sync up with the sso" do
        sso.name = "Bob The Bob"
        sso.username = "bob"
        sso.email = "bob@bob.com"
        sso.external_id = "1"

        user = DiscourseConnect.parse(sso.payload, server_session:).lookup_or_create_user

        sso.name = "Bill"
        sso.username = "Hokli$$!!"
        sso.email = "bob2@bob.com"

        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)
        expect(response.status).to eq(200)

        user.reload
        expect(user.email).to eq("bob2@bob.com")
        expect(user.name).to eq("Bill")
        expect(user.username).to eq("Hokli")
      end

      it "syncs a suspended user" do
        suspended_user = Fabricate(:user, suspended_till: 1.day.from_now)
        Fabricate(:single_sign_on_record, user: suspended_user, external_id: "1")

        sso.name = "Bill"
        sso.username = suspended_user.username
        sso.email = suspended_user.email
        sso.external_id = "1"

        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)

        expect(response.status).to eq(200)
        expect(suspended_user.reload.name).to eq("Bill")
      end

      it "can sync up with the sso without email" do
        sso.name = "Bob The Bob"
        sso.username = "bob"
        sso.email = "bob@bob.com"
        sso.external_id = "1"

        _user = DiscourseConnect.parse(sso.payload, server_session:).lookup_or_create_user

        sso.name = "Bill"
        sso.username = "Hokli$$!!"
        sso.email = nil

        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)
        expect(response.status).to eq(200)
      end

      it "handles a payload whose base64 contains a '+'" do
        encoded = Base64.strict_encode64("external_id=1&email=bob@bob.com&username=bob&name=Bob~~~")
        expect(encoded).to include("+")
        sig = OpenSSL::HMAC.hexdigest("sha256", sso_secret, encoded)

        post "/admin/users/sync_sso.json", params: { sso: encoded, sig: sig }
        expect(response.status).to eq(200)
        expect(User.find_by(username: "bob").name).to eq("Bob~~~")
      end

      it "creates new users" do
        sso.name = "Dr. Claw"
        sso.username = "dr_claw"
        sso.email = "dr@claw.com"
        sso.external_id = "2"
        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)
        expect(response.status).to eq(200)

        user = User.find_by_email("dr@claw.com")
        expect(user).to be_present
        expect(user.ip_address).to be_blank
      end

      it "triggers :sync_sso DiscourseEvent" do
        sso.name = "Bob The Bob"
        sso.username = "bob"
        sso.email = "bob@bob.com"
        sso.external_id = "1"

        user = DiscourseConnect.parse(sso.payload, server_session:).lookup_or_create_user

        sso.name = "Bill"
        sso.username = "Hokli$$!!"
        sso.email = "bob2@bob.com"

        events =
          DiscourseEvent.track_events do
            post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)
          end
        expect(events).to include(event_name: :sync_sso, params: [user])
      end

      it "returns an error for an invalid record" do
        sso.email = ""
        sso.name = ""
        sso.external_id = "1"

        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)
        expect(response.status).to eq(403)
        expect(response.parsed_body["message"]).to include("Primary email can't be blank")
      end

      it "returns an error for an invalid signature" do
        sso.name = "Dr. Claw"
        sso.username = "dr_claw"
        sso.email = "dr@claw.com"
        sso.external_id = "2"

        correct_payload = Rack::Utils.parse_query(sso.payload)
        post "/admin/users/sync_sso.json",
             params: correct_payload.merge(sig: "someincorrectsignature")
        expect(response.status).to eq(422)
        expect(response.parsed_body["message"]).to include(I18n.t("discourse_connect.login_error"))
        expect(response.parsed_body["message"]).not_to include(correct_payload["sig"])
      end

      it "returns 404 if the external id does not exist" do
        sso.name = "Dr. Claw"
        sso.username = "dr_claw"
        sso.email = "dr@claw.com"
        sso.external_id = ""
        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)
        expect(response.status).to eq(422)
        expect(response.parsed_body["message"]).to include(
          I18n.t("discourse_connect.blank_id_error"),
        )
      end

      it "returns the right message if the external id is banned" do
        sso.name = "Dr. Claw"
        sso.username = "dr_claw"
        sso.email = "dr@claw.com"
        sso.external_id = "none"
        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)
        expect(response.status).to eq(422)
        expect(response.parsed_body["message"]).to include(
          I18n.t("discourse_connect.banned_id_error"),
        )
      end
    end

    shared_examples "sso sync not allowed" do
      it "prevents sso sync with a 404 response" do
        sso.name = "Bob The Bob"
        sso.username = "bob"
        sso.email = "bob@bob.com"
        sso.external_id = "1"

        user = DiscourseConnect.parse(sso.payload, server_session:).lookup_or_create_user

        sso.name = "Bill"
        sso.username = "Hokli$$!!"
        sso.email = "bob2@bob.com"

        post "/admin/users/sync_sso.json", params: Rack::Utils.parse_query(sso.payload)

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))

        user.reload
        expect(user.email).to eq("bob@bob.com")
        expect(user.name).to eq("Bob The Bob")
        expect(user.username).to eq("bob")
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "sso sync not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "sso sync not allowed"
    end
  end

  describe "#disable_second_factor" do
    let(:second_factor) { user.create_totp(enabled: true) }
    let(:second_factor_backup) { user.generate_backup_codes }
    let(:security_key) { Fabricate(:user_security_key, user: user) }

    before do
      second_factor
      second_factor_backup
      security_key
    end

    context "when logged in as an admin" do
      before do
        sign_in(admin)
        expect(user.reload.user_second_factors.totps.first).to eq(second_factor)
      end

      it "disables second factor for another user" do
        expect do put "/admin/users/#{user.id}/disable_second_factor.json" end.to change {
          Jobs::CriticalUserEmail.jobs.length
        }.by(1)

        expect(response.status).to eq(200)
        expect(user.reload.user_second_factors).to be_empty
        expect(user.reload.security_keys).to be_empty

        job_args = Jobs::CriticalUserEmail.jobs.first["args"].first

        expect(job_args["user_id"]).to eq(user.id)
        expect(job_args["type"]).to eq("account_second_factor_disabled")
      end

      it "rejects disabling second factor for the current user" do
        put "/admin/users/#{admin.id}/disable_second_factor.json"

        expect(response.status).to eq(403)
      end

      describe "when user has only one second factor type enabled" do
        it "disables security key authentication" do
          user.user_second_factors.destroy_all

          put "/admin/users/#{user.id}/disable_second_factor.json"

          expect(response.status).to eq(200)
        end

        it "disables TOTP authentication" do
          user.security_keys.destroy_all

          put "/admin/users/#{user.id}/disable_second_factor.json"

          expect(response.status).to eq(200)
        end
      end

      describe "when user does not have second factor enabled" do
        it "returns 400 when second factor is not enabled" do
          user.user_second_factors.destroy_all
          user.security_keys.destroy_all

          put "/admin/users/#{user.id}/disable_second_factor.json"

          expect(response.status).to eq(400)
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "prevents disabling the second factor with a 403 response" do
        expect do put "/admin/users/#{user.id}/disable_second_factor.json" end.not_to change {
          Jobs::CriticalUserEmail.jobs.length
        }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))

        expect(user.reload.user_second_factors).not_to be_empty
        expect(user.reload.security_keys).not_to be_empty
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents disabling the second factor with a 403 response" do
        expect do put "/admin/users/#{user.id}/disable_second_factor.json" end.not_to change {
          Jobs::CriticalUserEmail.jobs.length
        }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))

        expect(user.reload.user_second_factors).not_to be_empty
        expect(user.reload.security_keys).not_to be_empty
      end
    end
  end

  describe "#penalty_history" do
    let(:logger) { StaffActionLogger.new(admin) }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      def find_logs(action)
        UserHistory.where(target_user_id: user.id, action: UserHistory.actions[action])
      end

      it "allows admins to clear a user's history" do
        logger.log_user_suspend(user, "suspend reason")
        logger.log_user_unsuspend(user)
        logger.log_unsilence_user(user)
        logger.log_silence_user(user)

        delete "/admin/users/#{user.id}/penalty_history.json"
        expect(response.code).to eq("200")

        expect(find_logs(:suspend_user)).to be_blank
        expect(find_logs(:unsuspend_user)).to be_blank
        expect(find_logs(:silence_user)).to be_blank
        expect(find_logs(:unsilence_user)).to be_blank

        expect(find_logs(:removed_suspend_user)).to be_present
        expect(find_logs(:removed_unsuspend_user)).to be_present
        expect(find_logs(:removed_silence_user)).to be_present
        expect(find_logs(:removed_unsilence_user)).to be_present
      end
    end

    shared_examples "penalty history deletion not allowed" do
      it "prevents clearing of a user's penalty history with a 404 response" do
        delete "/admin/users/#{user.id}/penalty_history.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "penalty history deletion not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "penalty history deletion not allowed"
    end
  end

  describe "#delete_posts_batch" do
    shared_examples "post batch deletion possible" do
      context "when user is is invalid" do
        it "returns 404 for an invalid user" do
          put "/admin/users/nothing/delete_posts_batch.json"

          expect(response.status).to eq(404)
        end
      end

      context "when there are user posts" do
        before do
          post = Fabricate(:post, user: user)
          Fabricate(:post, topic: post.topic, user: user)
          Fabricate(:post, user: user)
        end

        it "returns how many posts were deleted" do
          put "/admin/users/#{user.id}/delete_posts_batch.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["posts_deleted"]).to eq(3)
        end
      end

      context "when there are no posts left to be deleted" do
        it "returns correct json" do
          put "/admin/users/#{user.id}/delete_posts_batch.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["posts_deleted"]).to eq(0)
        end
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "post batch deletion possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "post batch deletion possible"

      context "when target user is another moderator" do
        fab!(:target_moderator, :moderator)

        it "denies access with a 403 response" do
          put "/admin/users/#{target_moderator.id}/delete_posts_batch.json"
          expect(response.status).to eq(403)
        end
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents batch deletion of posts with a 404 response" do
        put "/admin/users/#{user.id}/delete_posts_batch.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(response.parsed_body["posts_deleted"]).to be_nil
      end
    end
  end

  describe "#delete_posts_decider" do
    shared_examples "delete_posts_decider accessible" do |acting_user_role|
      let(:acting_user) { send(acting_user_role) }

      context "when user exists" do
        fab!(:target_user, :user)

        context "when post count is below or equal to threshold" do
          before { SiteSetting.delete_all_posts_background_threshold = 10 }

          it "returns job_enqueued: false with correct post_count" do
            post "/admin/users/#{target_user.id}/delete_posts_decider.json"
            expect(response.status).to eq(200)
            expect(response.parsed_body["job_enqueued"]).to eq(false)
            expect(response.parsed_body["post_count"]).to eq(0)
          end
        end

        context "when post count exceeds threshold" do
          before do
            SiteSetting.delete_all_posts_background_threshold = 1
            Fabricate.times(2, :post, user: target_user)
            target_user.reload
            target_user.user_stat.update!(post_count: 2)

            allow(Jobs).to receive(:enqueue)
          end

          it "enqueues the delete_user_posts job and returns job_enqueued: true with correct post_count" do
            post "/admin/users/#{target_user.id}/delete_posts_decider.json"

            expect(Jobs).to have_received(:enqueue).with(
              :delete_user_posts,
              include(user_id: target_user.id, acting_user_id: acting_user.id),
            )

            expect(response.status).to eq(200)
            expect(response.parsed_body["job_enqueued"]).to eq(true)
            expect(response.parsed_body["post_count"]).to eq(2)
          end
        end

        context "when threshold is 0" do
          it "does not allow threshold to be set to 0" do
            expect { SiteSetting.delete_all_posts_background_threshold = 0 }.to raise_error(
              Discourse::InvalidParameters,
            )
          end
        end
      end

      context "when user does not exist" do
        it "returns 404 not found" do
          post "/admin/users/999999/delete_posts_decider.json"

          expect(response.status).to eq(404)
          expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        end
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "delete_posts_decider accessible", :admin
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "delete_posts_decider accessible", :moderator

      context "when target user is another moderator" do
        fab!(:target_moderator, :moderator)

        it "denies access with a 403 response" do
          post "/admin/users/#{target_moderator.id}/delete_posts_decider.json"
          expect(response.status).to eq(403)
        end
      end

      context "when user has too many posts to delete" do
        fab!(:target_user) do
          user = Fabricate(:user)
          Fabricate.times(16, :post, user: user)
          user.reload
          user.user_stat.update!(post_count: 16)
          user
        end

        it "denies access with a 403 response due to insufficient permissions" do
          post "/admin/users/#{target_user.id}/delete_posts_decider.json"
          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        end
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "denies access with a 404 response" do
        post "/admin/users/#{user.id}/delete_posts_decider.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#merge" do
    fab!(:target_user, :user)
    fab!(:topic) { Fabricate(:topic, user: user) }
    fab!(:first_post) { Fabricate(:post, topic: topic, user: user) }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "rejects self-merges without enqueueing a job" do
        expect do
          post "/admin/users/#{user.id}/merge.json", params: { target_username: user.username }
        end.not_to change { Jobs::MergeUser.jobs.size }

        expect(response.status).to eq(403)
      end

      it "merges the source user into the target user" do
        Jobs.run_immediately!
        post "/admin/users/#{user.id}/merge.json", params: { target_username: target_user.username }

        expect(response.status).to eq(200)
        expect(topic.reload.user_id).to eq(target_user.id)
        expect(first_post.reload.user_id).to eq(target_user.id)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "fails to merge source user to target user with 403 response" do
        Jobs.run_immediately!
        post "/admin/users/#{user.id}/merge.json", params: { target_username: target_user.username }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))

        expect(topic.reload.user_id).to eq(user.id)
        expect(first_post.reload.user_id).to eq(user.id)
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents  merging source user to target user with a 404 response" do
        Jobs.run_immediately!
        post "/admin/users/#{user.id}/merge.json", params: { target_username: target_user.username }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))

        expect(topic.reload.user_id).to eq(user.id)
        expect(first_post.reload.user_id).to eq(user.id)
      end
    end
  end

  describe "#sso_record" do
    fab!(:sso_record) do
      SingleSignOnRecord.create!(
        user_id: user.id,
        external_id: "12345",
        external_email: user.email,
        last_payload: "",
      )
    end

    before do
      SiteSetting.discourse_connect_url = "https://www.example.com/sso"
      SiteSetting.discourse_connect_secret = "x" * 10
      SiteSetting.enable_discourse_connect = true
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "deletes the record" do
        delete "/admin/users/#{user.id}/sso_record.json"

        expect(response.status).to eq(200)
        expect(user.single_sign_on_record).to eq(nil)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "prevents deletion of sso record with a 403 response" do
        delete "/admin/users/#{user.id}/sso_record.json"

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        expect(user.single_sign_on_record).to be_present
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents deletion of sso record with a 404 response" do
        delete "/admin/users/#{user.id}/sso_record.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(user.single_sign_on_record).to be_present
      end
    end
  end

  describe "#delete_associated_accounts" do
    fab!(:user_associated_accounts) do
      UserAssociatedAccount.create!(
        provider_name: "github",
        provider_uid: "123456789",
        user_id: user.id,
        last_used: 1.second.ago,
      )
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "deletes the record and logs the deletion" do
        upload = Fabricate(:upload)
        user_associated_accounts.update!(avatar_upload_id: upload.id)
        user.user_avatar.update!(selected_user_associated_account_id: user_associated_accounts.id)

        put "/admin/users/#{user.id}/delete_associated_accounts.json"

        expect(response.status).to eq(200)
        expect(user.user_associated_accounts).to eq([])
        expect(user.user_avatar.reload.selected_user_associated_account_id).to be_nil
        expect(UploadReference.where(target: user_associated_accounts)).not_to exist
        expect(UserHistory.last).to have_attributes(
          acting_user_id: admin.id,
          target_user_id: user.id,
          action: UserHistory.actions[:delete_associated_accounts],
        )
        # first option is for ruby 3.3 and the other for 3.4
        expect(UserHistory.last.previous_value).to include(':uid=>"123456789"').or include(
               'uid: "123456789"',
             )
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "prevents deletion of associated accounts with a 403 response" do
        put "/admin/users/#{user.id}/delete_associated_accounts.json"

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        expect(user.user_associated_accounts).to be_present
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents deletion of associated accounts with a 404 response" do
        put "/admin/users/#{user.id}/delete_associated_accounts.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(user.user_associated_accounts).to be_present
      end
    end
  end

  describe "#anonymize" do
    shared_examples "user anonymization possible" do
      it "anonymizes the user" do
        put "/admin/users/#{user.id}/anonymize.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["username"]).to be_present
      end

      it "supports `anonymize_ip`" do
        Jobs.run_immediately!
        sl = Fabricate(:search_log, user_id: user.id)
        put "/admin/users/#{user.id}/anonymize.json?anonymize_ip=127.0.0.2"
        expect(response.status).to eq(200)
        expect(response.parsed_body["username"]).to be_present
        expect(sl.reload.ip_address).to eq("127.0.0.2")
      end
    end

    context "when logged in as admin" do
      before { sign_in(admin) }

      include_examples "user anonymization possible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "user anonymization possible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents anonymizing user with a 404 response" do
        put "/admin/users/#{user.id}/anonymize.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(response.parsed_body["username"]).to be_nil
      end
    end
  end

  describe "#reset_bounce_score" do
    before { user.user_stat.update!(bounce_score: 10) }

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "resets the bounce score" do
        post "/admin/users/#{user.id}/reset-bounce-score.json"

        expect(response.status).to eq(200)
        expect(user.reload.user_stat.bounce_score).to eq(0)
        expect(UserHistory.last.action).to eq(UserHistory.actions[:reset_bounce_score])
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "prevents resetting the bounce score with a 404 response" do
        post "/admin/users/#{user.id}/reset-bounce-score.json"

        expect(response.status).to eq(404)
        expect(user.reload.user_stat.bounce_score).to eq(10)
      end
    end
  end

  describe "#new_bot" do
    describe "bots" do
      it "serves a directly loaded HTML form for admins" do
        sign_in(admin)

        get "/admin/users/bots/new"

        expect(response.status).to eq(200)
        expect(response.media_type).to eq("text/html")
      end

      it "returns the site's bot form defaults as JSON for admins" do
        sign_in(admin)
        SiteSetting.default_trust_level = 2
        SiteSetting.full_name_requirement = "optional_at_signup"

        get "/admin/users/bots/new.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq("default_trust_level" => 2, "name_required" => false)
      end

      it "reports when the site's full-name policy requires a name" do
        sign_in(admin)
        SiteSetting.full_name_requirement = "required_at_signup"

        get "/admin/users/bots/new.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["name_required"]).to eq(true)
      end

      it "rejects anonymous requests for JSON metadata" do
        get "/admin/users/bots/new.json"

        expect(response.status).to be_in([403, 404])
        expect(response.parsed_body).not_to have_key("default_trust_level")
      end

      it "rejects regular users and moderators requesting JSON metadata" do
        [user, moderator].each do |actor|
          sign_in(actor)

          get "/admin/users/bots/new.json"

          expect(response.status).to be_in([403, 404])
          expect(response.parsed_body).not_to have_key("default_trust_level")
        end
      end

      it "rejects anonymous visitors" do
        get "/admin/users/bots/new"

        expect(response.status).to be_in([403, 404])
      end

      it "rejects regular users" do
        sign_in(user)

        get "/admin/users/bots/new"

        expect(response.status).to be_in([403, 404])
      end

      it "rejects moderators" do
        sign_in(moderator)

        get "/admin/users/bots/new"

        expect(response.status).to be_in([403, 404])
      end
    end
  end

  describe "#bot_username_suggestion" do
    describe "bots" do
      it "suggests an available username from the name for admins" do
        Fabricate(:user, username: "release_helper")
        sign_in(admin)

        get "/admin/users/bots/username_suggestion.json", params: { name: "Release helper" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["username"]).to eq("Release_helper1")
      end

      it "rejects moderators" do
        sign_in(Fabricate(:moderator))

        get "/admin/users/bots/username_suggestion.json", params: { name: "Release helper" }

        expect(response.status).to eq(404)
      end
    end
  end

  describe "#interactive_bot" do
    describe "bots" do
      fab!(:bot) { Fabricate(:user, id: -1234) }

      it "allows admins to enable and disable interactivity and logs changes" do
        sign_in(admin)

        [true, false].each do |enabled|
          expect do
            put "/admin/users/#{bot.id}/interactive_bot.json",
                params: {
                  interactive_bot: enabled,
                },
                as: :json
          end.to change(UserHistory, :count).by(1)

          expect(response.status).to eq(204)
          expect(bot.reload.interactive_bot).to eq(enabled)
          expect(UserHistory.last).to have_attributes(
            action: UserHistory.actions[:change_bot_interactivity],
            acting_user_id: admin.id,
            target_user_id: bot.id,
            previous_value: (!enabled).to_s,
            new_value: enabled.to_s,
          )
        end
      end

      it "does not log unchanged values" do
        sign_in(admin)

        expect do
          put "/admin/users/#{bot.id}/interactive_bot.json",
              params: {
                interactive_bot: false,
              },
              as: :json
        end.not_to change(UserHistory, :count)

        expect(response.status).to eq(204)
      end

      it "rejects anonymous users, regular users, and moderators" do
        [nil, user, moderator].each do |actor|
          sign_in(actor) if actor

          expect do
            put "/admin/users/#{bot.id}/interactive_bot.json", params: { interactive_bot: true }
          end.to not_change { bot.reload.interactive_bot }.and(not_change(UserHistory, :count))

          expect(response.status).to be_in([403, 404])
        end
      end

      it "rejects human accounts and the system account" do
        sign_in(admin)

        [user, Discourse.system_user].each do |target|
          expect do
            put "/admin/users/#{target.id}/interactive_bot.json", params: { interactive_bot: true }
          end.to not_change { target.reload.interactive_bot }.and(not_change(UserHistory, :count))

          expect(response.status).to eq(403)
        end
      end

      it "requires a boolean and rejects missing or malformed values" do
        sign_in(admin)
        bot.update!(interactive_bot: true)

        [
          {},
          { interactive_bot: nil },
          { interactive_bot: "invalid" },
          { interactive_bot: [] },
        ].each do |attributes|
          expect do
            put "/admin/users/#{bot.id}/interactive_bot.json", params: attributes, as: :json
          end.to not_change { bot.reload.interactive_bot }.and(not_change(UserHistory, :count))

          expect(response.status).to eq(422)
        end
      end

      it "accepts form-encoded false and returns interactivity in admin detail JSON" do
        bot.update!(interactive_bot: true)
        sign_in(admin)

        get "/admin/users/#{bot.id}.json"
        expect(response.parsed_body["interactive_bot"]).to eq(true)

        put "/admin/users/#{bot.id}/interactive_bot.json", params: { interactive_bot: "false" }
        expect(response.status).to eq(204)
        expect(bot.reload.interactive_bot).to eq(false)
      end

      it "returns not found for a missing bot" do
        sign_in(admin)

        put "/admin/users/-999999/interactive_bot.json", params: { interactive_bot: true }

        expect(response.status).to eq(404)
      end
    end
  end

  describe "#create_bot" do
    describe "bots" do
      context "with a plugin bot creation parameter" do
        let(:plugin) { Plugin::Instance.new }
        let(:received) { [] }

        before do
          sign_in(admin)
          @original_bot_creation_params = DiscoursePluginRegistry.bot_creation_params.dup
          plugin.register_bot_creation_param(:test_bot_option) do |bot, value|
            received << [bot.id, value]
          end
        end

        after { DiscoursePluginRegistry.bot_creation_params.replace(@original_bot_creation_params) }

        it "accepts scalar parameters inside the bot envelope" do
          post "/admin/users/bots.json",
               params: {
                 bot: {
                   username: "plugin_bot",
                   test_bot_option: true,
                 },
               }
          expect(response.status).to eq(201)
          expect(received).to eq([[response.parsed_body.dig("user", "id"), "true"]])
        end

        it "ignores parameters outside the envelope and non-scalar values" do
          post "/admin/users/bots.json",
               params: {
                 bot: {
                   username: "nested_bot",
                   test_bot_option: {
                     admin: true,
                   },
                 },
                 test_bot_option: true,
               }
          expect(response.status).to eq(201)
          expect(received).to be_empty
        end
      end

      let(:bot_params) { { name: "Release helper", username: "release_helper", trust_level: 0 } }

      it "rejects anonymous requests without creating a user" do
        expect do post "/admin/users/bots.json", params: { bot: bot_params } end.not_to change(
          User,
          :count,
        )

        expect(response.status).to be_in([403, 404])
      end

      it "rejects regular users and moderators without creating a user" do
        [user, moderator].each do |actor|
          sign_in(actor)

          expect do post "/admin/users/bots.json", params: { bot: bot_params } end.not_to change(
            User,
            :count,
          )

          expect(response.status).to be_in([403, 404])
        end
      end

      context "when signed in as an admin" do
        before { sign_in(admin) }

        it "creates an interactive bot and records the chosen setting" do
          post "/admin/users/bots.json",
               params: {
                 bot: bot_params.merge(interactive_bot: true),
               },
               as: :json

          expect(response.status).to eq(201)
          bot = User.find(response.parsed_body.dig("user", "id"))
          expect(bot.interactive_bot).to eq(true)
          expect(response.parsed_body.dig("user", "interactive_bot")).to eq(true)
          expect(
            UserHistory.find_by!(
              action: UserHistory.actions[:create_bot],
              target_user_id: bot.id,
            ).details,
          ).to include("interactive_bot: true")
        end

        it "creates a non-interactive bot by default" do
          post "/admin/users/bots.json", params: { bot: bot_params }, as: :json

          expect(response.status).to eq(201)
          expect(response.parsed_body.dig("user", "interactive_bot")).to eq(false)
        end

        it "rejects explicitly malformed interactivity values without creating a user" do
          [nil, "invalid", [true], { enabled: true }].each do |value|
            expect do
              post "/admin/users/bots.json",
                   params: {
                     bot: bot_params.merge(interactive_bot: value),
                   },
                   as: :json
            end.not_to change(User, :count)

            expect(response.status).to eq(422),
            "Expected interactive_bot=#{value.inspect} to be rejected: #{response.body}"
          end
        end

        it "returns the created admin-user representation and a Location header" do
          SiteSetting.default_trust_level = 4

          expect do post "/admin/users/bots.json", params: { bot: bot_params } end.to change(
            User,
            :count,
          ).by(1)

          expect(response.status).to eq(201)
          bot = User.find_by!(username: bot_params[:username])
          expect(response.parsed_body.keys).to contain_exactly("user")
          expect(response.parsed_body["user"]).to include(
            "id" => bot.id,
            "username" => bot.username,
            "name" => bot.name,
            "trust_level" => 0,
            "admin" => false,
            "moderator" => false,
            "active" => true,
          )
          expect(response.headers["Location"]).to end_with("/admin/users/#{bot.id}/#{bot.username}")
        end

        it "accepts a JSON-encoded bot envelope through the real request parser" do
          post "/admin/users/bots.json", params: { bot: bot_params }, as: :json

          expect(response.status).to eq(201), response.body
          bot = User.find_by!(username: bot_params[:username])
          expect(response.parsed_body.dig("user", "id")).to eq(bot.id)
          expect(bot).to have_attributes(
            name: bot_params[:name],
            username: bot_params[:username],
            trust_level: bot_params[:trust_level],
            admin: false,
            moderator: false,
          )
        end

        it "rejects creation on an archived site without persisting an account" do
          SiteSetting.site_archived = true

          expect do post "/admin/users/bots.json", params: { bot: bot_params } end.not_to change(
            User,
            :count,
          )

          expect(response.status).to eq(503)
          expect(response.parsed_body["errors"]).to include(I18n.t("site_archived_error"))
        end

        it "returns normal validation errors for an invalid contract" do
          expect do
            post "/admin/users/bots.json", params: { bot: bot_params.merge(username: "") }
          end.not_to change(User, :count)

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to be_a(Array)
          expect(response.parsed_body["errors"]).to be_present
        end

        it "rejects an omitted or blank required name without creating a user or audit entry" do
          SiteSetting.full_name_requirement = "required_at_signup"

          [{}, { name: nil }, { name: "" }, { name: " " }].each do |name_attributes|
            expect do
              post "/admin/users/bots.json",
                   params: {
                     bot: bot_params.except(:name).merge(name_attributes),
                   },
                   as: :json
            end.to not_change(User, :count).and(not_change(UserHistory, :count))

            expect(response.status).to eq(422), "Expected #{name_attributes.inspect} to be rejected"
            expect(response.parsed_body["errors"]).to be_present
          end
        end

        it "allows an omitted or blank name when full names are optional at signup" do
          SiteSetting.full_name_requirement = "optional_at_signup"

          [{}, { name: nil }, { name: "" }].each_with_index do |name_attributes, index|
            attributes =
              bot_params.except(:name).merge(name_attributes, username: "release_helper_#{index}")

            expect do
              post "/admin/users/bots.json", params: { bot: attributes }, as: :json
            end.to change(User, :count).by(1)

            expect(response.status).to eq(201), response.body
            expect(User.find_by!(username: attributes[:username]).name).to be_blank
          end
        end

        it "returns normal model errors and creates no duplicate account on retry" do
          post "/admin/users/bots.json", params: { bot: bot_params }
          expect(response.status).to eq(201)

          expect do post "/admin/users/bots.json", params: { bot: bot_params } end.not_to change(
            User,
            :count,
          )

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to be_a(Array)
          expect(response.parsed_body["errors"]).to be_present
        end

        it "accepts explicit admin provisioning when public signup and local login are disabled" do
          SiteSetting.allow_new_registrations = false
          SiteSetting.enable_local_logins = false
          SiteSetting.must_approve_users = true
          SiteSetting.allowed_email_domains = "company.example"

          post "/admin/users/bots.json", params: { bot: bot_params }

          expect(response.status).to eq(201)
          expect(User.find_by!(username: bot_params[:username])).to have_attributes(
            active: true,
            approved: true,
          )
        end

        it "accepts explicit admin provisioning when DiscourseConnect is enforced" do
          SiteSetting.discourse_connect_url = "https://sso.example.com"
          SiteSetting.discourse_connect_secret = "a-long-discourse-connect-secret"
          SiteSetting.enable_discourse_connect = true

          post "/admin/users/bots.json", params: { bot: bot_params }

          expect(response.status).to eq(201)
        end

        it "logs the creating admin and bot in the staff audit history" do
          post "/admin/users/bots.json", params: { bot: bot_params }

          expect(response.status).to eq(201)
          expect(UserHistory.find_by!(action: UserHistory.actions[:create_bot])).to have_attributes(
            action: UserHistory.actions[:create_bot],
            acting_user_id: admin.id,
            target_user_id: response.parsed_body.dig("user", "id"),
          )
        end

        it "ignores prohibited bot attributes while creating an unprivileged account" do
          post "/admin/users/bots.json",
               params: {
                 bot:
                   bot_params.merge(
                     admin: true,
                     moderator: true,
                     id: -9999,
                     active: false,
                     approved: false,
                     approved_by_id: user.id,
                     email: "forged@example.com",
                     password: "a-secret-password",
                     api_key: "a-secret-api-key",
                     custom_fields: {
                       privileged: true,
                     },
                     user_fields: {
                       "1" => "forged",
                     },
                   ),
               },
               as: :json

          expect(response.status).to eq(201)
          bot = User.find(response.parsed_body.dig("user", "id"))
          expect(bot).to have_attributes(
            username: bot_params[:username],
            admin: false,
            moderator: false,
            active: true,
            approved: true,
            approved_by_id: admin.id,
            password_hash: nil,
          )
          expect(bot.id).not_to eq(-9999)
          expect(bot.email).to match(/\A[0-9a-f]+@does-not-exist\.invalid\z/)
          expect(bot.api_keys).to be_empty
          expect(bot.custom_fields).to be_empty
          expect(bot.user_fields).to be_blank
        end

        it "requires a username inside the bot envelope" do
          expect do
            post "/admin/users/bots.json",
                 params: {
                   bot: bot_params.except(:username),
                   username: "outside_bot",
                 },
                 as: :json
          end.to not_change(User, :count).and(not_change(UserHistory, :count))

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to be_present
        end

        it "ignores properties outside the bot envelope" do
          expect do
            post "/admin/users/bots.json",
                 params: {
                   bot: bot_params,
                   id: -9999,
                   username: "outside_bot",
                   trust_level: 4,
                   admin: true,
                   moderator: true,
                   active: false,
                   approved: false,
                   email: "forged@example.com",
                   password: "a-secret-password",
                   api_key: "a-secret-api-key",
                   unexpected: "value",
                 }
          end.to change(User, :count).by(1)

          expect(response.status).to eq(201)
          bot = User.find(response.parsed_body.dig("user", "id"))
          expect(bot).to have_attributes(
            username: bot_params[:username],
            trust_level: bot_params[:trust_level],
            admin: false,
            moderator: false,
            active: true,
            approved: true,
            password_hash: nil,
          )
          expect(bot.id).not_to eq(-9999)
          expect(bot.email).to match(/\A[0-9a-f]+@does-not-exist\.invalid\z/)
          expect(bot.api_keys).to be_empty
        end

        it "ignores a root user object in a JSON request" do
          expect do
            post "/admin/users/bots.json",
                 params: {
                   bot: bot_params,
                   user: {
                     username: "outside_bot",
                     trust_level: 4,
                     admin: true,
                     moderator: true,
                     email: "forged@example.com",
                     password: "a-secret-password",
                     api_key: "a-secret-api-key",
                   },
                 },
                 as: :json
          end.to change(User, :count).by(1)

          expect(response.status).to eq(201)
          bot = User.find(response.parsed_body.dig("user", "id"))
          expect(bot).to have_attributes(
            username: bot_params[:username],
            trust_level: bot_params[:trust_level],
            admin: false,
            moderator: false,
            password_hash: nil,
          )
          expect(bot.email).to match(/\A[0-9a-f]+@does-not-exist\.invalid\z/)
          expect(bot.api_keys).to be_empty
        end

        it "requires an object-shaped bot envelope" do
          [nil, "release_helper", [bot_params]].each do |value|
            expect do
              post "/admin/users/bots.json", params: { bot: value }, as: :json
            end.not_to change(User, :count)

            expect(response.status).to eq(400)
          end
        end

        it "rejects missing and out-of-range trust levels without creating accounts" do
          [nil, -1, 5, ""].each do |value|
            expect do
              post "/admin/users/bots.json",
                   params: {
                     bot: bot_params.merge(trust_level: value),
                   },
                   as: :json
            end.not_to change(User, :count)

            expect(response.status).to eq(422),
            "Expected trust_level=#{value.inspect} to be rejected: #{response.body}"
            expect(response.parsed_body["errors"]).to be_present
          end
        end

        it "requires the normal CSRF token for creation" do
          ActionController::Base.allow_forgery_protection = true

          expect do post "/admin/users/bots.json", params: { bot: bot_params } end.not_to change(
            User,
            :count,
          )

          expect(response.status).to eq(403)
        ensure
          ActionController::Base.allow_forgery_protection = false
        end

        it "continues to reject bot targets in existing privilege-grant endpoints" do
          post "/admin/users/bots.json", params: { bot: bot_params }
          expect(response.status).to eq(201)
          bot = User.find(response.parsed_body.dig("user", "id"))

          %w[grant_admin grant_moderation].each do |action|
            put "/admin/users/#{bot.id}/#{action}.json"

            expect(response.status).to eq(403)
            expect(bot.reload).to have_attributes(admin: false, moderator: false)
          end
          expect(AdminConfirmation.exists_for?(bot.id)).to eq(false)
        end

        context "with an API key" do
          let(:key_params) do
            {
              description: "Release key",
              scope_mode: "granular",
              scopes: [{ scope_id: "topics:write", topic_id: "1" }],
            }
          end

          it "creates a key for the bot and returns it once" do
            expect do
              post "/admin/users/bots.json", params: { bot: bot_params, key: key_params }, as: :json
            end.to change(User, :count).by(1).and change(ApiKey, :count).by(1)

            expect(response.status).to eq(201)
            bot = User.find(response.parsed_body.dig("user", "id"))
            api_key = ApiKey.last
            expect(api_key).to have_attributes(user: bot, created_by: admin, scope_mode: "granular")
            expect(response.parsed_body.dig("key", "key")).to be_present
            expect(ApiKey.with_key(response.parsed_body.dig("key", "key")).first).to eq(api_key)
          end

          it "returns no key when none was requested" do
            post "/admin/users/bots.json", params: { bot: bot_params }

            expect(response.status).to eq(201)
            expect(response.parsed_body).not_to have_key("key")
          end

          it "rejects an unknown scope without creating the bot" do
            key_params[:scopes] = [{ scope_id: "topics:explode" }]

            expect do
              post "/admin/users/bots.json", params: { bot: bot_params, key: key_params }
            end.to not_change(User, :count).and not_change(ApiKey, :count)
            expect(response.status).to eq(400)
          end

          it "rejects malformed scopes without creating the bot" do
            key_params[:scopes] = ["topics:write"]

            expect do
              post "/admin/users/bots.json", params: { bot: bot_params, key: key_params }, as: :json
            end.to not_change(User, :count).and not_change(ApiKey, :count)
            expect(response.status).to eq(400)
          end

          it "returns key validation errors without creating the bot" do
            key_params[:scopes] = []

            expect do
              post "/admin/users/bots.json", params: { bot: bot_params, key: key_params }, as: :json
            end.to not_change(User, :count).and not_change(ApiKey, :count)
            expect(response.status).to eq(422)
          end

          it "requires an object-shaped key" do
            expect do
              post "/admin/users/bots.json", params: { bot: bot_params, key: "a-key" }
            end.not_to change(User, :count)
            expect(response.status).to eq(400)
          end
        end
      end

      context "with rate limiting enabled for the admin" do
        before do
          sign_in(admin)
          RateLimiter.enable
        end

        after { RateLimiter.disable }

        it "allows ten attempts per minute, blocks the eleventh, and allows creation after reset" do
          freeze_time
          10.times do
            post "/admin/users/bots.json", params: { bot: bot_params.merge(username: "") }
            expect(response.status).to eq(422)
          end

          expect do post "/admin/users/bots.json", params: { bot: bot_params } end.not_to change(
            User,
            :count,
          )
          expect(response.status).to eq(429)

          freeze_time 61.seconds.from_now
          post "/admin/users/bots.json", params: { bot: bot_params }
          expect(response.status).to eq(201)
        end
      end
    end
  end
end
