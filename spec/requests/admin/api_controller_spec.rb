# frozen_string_literal: true

require "rotp"

RSpec.describe Admin::ApiController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  fab!(:key1, refind: false) { Fabricate(:api_key, description: "my key") }
  fab!(:key2, refind: false) { Fabricate(:api_key, user: admin) }
  fab!(:key3, refind: false) { Fabricate(:api_key, user: admin) }

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns keys successfully" do
        get "/admin/api/keys.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].length).to eq(3)
      end

      describe "when limit params is invalid" do
        include_examples "invalid limit params",
                         "/admin/api/keys.json",
                         described_class::INDEX_LIMIT
      end

      it "filters keys by username across pages" do
        Fabricate(:api_key, user: admin, hidden: true)
        Fabricate(:api_key, user: user)

        get "/admin/api/keys.json", params: { username: admin.username.upcase, limit: 1 }

        expect(response.status).to eq(200)
        expect(response.parsed_body["total_rows_keys"]).to eq(2)
        expect(response.parsed_body["keys"].pluck("id")).to eq([key3.id])

        get response.parsed_body.fetch("load_more_keys")

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq([key2.id])
        expect(response.parsed_body["load_more_keys"]).to be_nil
      end

      it "combines username and audit filters across pages, including revoked keys" do
        bot = Fabricate(:bot)
        started_at = 1.day.ago
        active = Fabricate(:api_key, user:, created_by: bot, created_at: 2.hours.ago)
        revoked =
          Fabricate(
            :api_key,
            user:,
            created_by: bot,
            created_at: 3.hours.ago,
            revoked_at: 1.hour.ago,
          )
        Fabricate(:api_key, created_by: bot, created_at: 2.days.ago)
        Fabricate(:api_key, user:, created_by: admin)
        Fabricate(:api_key, user: bot, created_by: bot, created_at: 2.hours.ago)

        get "/admin/api/keys.json",
            params: {
              username: " #{user.username} ",
              created_by_id: " #{bot.id} ",
              created_from: " #{started_at.iso8601} ",
              created_through: " #{Time.current.iso8601} ",
              limit: 1,
            }
        expect(response.parsed_body["total_rows_keys"]).to eq(2)
        expect(response.parsed_body["keys"].pluck("id")).to eq([active.id])

        get response.parsed_body.fetch("load_more_keys")
        expect(response.parsed_body["keys"].pluck("id")).to eq([revoked.id])
      end

      it "rejects audit creator ids outside the negative int4 range and identifies an invalid end time" do
        window = { created_from: 1.day.ago.iso8601, created_through: Time.current.iso8601 }

        [0, -2_147_483_649].each do |invalid_id|
          get "/admin/api/keys.json", params: window.merge(created_by_id: invalid_id)
          expect(response).to have_http_status(:bad_request)
          expect(response.parsed_body["errors"].join).to include("created_by_id")
        end

        get "/admin/api/keys.json",
            params: window.merge(created_by_id: -2_147_483_648, created_through: "not-a-timestamp")
        expect(response).to have_http_status(:bad_request)
        expect(response.parsed_body["errors"].join).to include("created_through")
      end

      it "returns an empty list for an unknown username and ignores blank filters" do
        get "/admin/api/keys.json", params: { username: "missing-account" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"]).to eq([])

        get "/admin/api/keys.json",
            params: {
              username: "  ",
              created_by_id: " ",
              created_from: "",
              created_through: " ",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to contain_exactly(
          key1.id,
          key2.id,
          key3.id,
        )
      end

      it "can paginate results" do
        get "/admin/api/keys.json?offset=0&limit=2"

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].map { |x| x["id"] }).to contain_exactly(
          key3.id,
          key2.id,
        )

        get "/admin/api/keys.json?offset=1&limit=2"

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].map { |x| x["id"] }).to contain_exactly(
          key2.id,
          key1.id,
        )

        get "/admin/api/keys.json?offset=2&limit=2"

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].map { |x| x["id"] }).to contain_exactly(key1.id)
      end

      it "sorts keys by last_used_at keeping active keys above revoked keys" do
        key1.update_columns(last_used_at: nil)
        key2.update_columns(last_used_at: 3.days.ago)
        key3.update_columns(last_used_at: 1.day.ago)
        revoked_never_used = Fabricate(:api_key, last_used_at: nil, revoked_at: 1.minute.ago)
        revoked_older_used =
          Fabricate(:api_key, last_used_at: 4.days.ago, revoked_at: 2.minutes.ago)
        revoked_recent_used =
          Fabricate(:api_key, last_used_at: 1.hour.ago, revoked_at: 3.minutes.ago)

        get "/admin/api/keys.json", params: { order: "last_used_at" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [
            key3.id,
            key2.id,
            key1.id,
            revoked_recent_used.id,
            revoked_older_used.id,
            revoked_never_used.id,
          ],
        )

        get "/admin/api/keys.json", params: { order: "last_used_at", asc: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [
            key1.id,
            key2.id,
            key3.id,
            revoked_never_used.id,
            revoked_older_used.id,
            revoked_recent_used.id,
          ],
        )
      end

      it "sorts keys by created_at keeping active keys above revoked keys" do
        key1.update_columns(created_at: 3.days.ago)
        key2.update_columns(created_at: 1.day.ago)
        key3.update_columns(created_at: 2.days.ago)
        revoked_older_created =
          Fabricate(:api_key, created_at: 5.days.ago, revoked_at: 1.minute.ago)
        revoked_newer_created =
          Fabricate(:api_key, created_at: 1.hour.ago, revoked_at: 2.minutes.ago)

        get "/admin/api/keys.json", params: { order: "created_at", asc: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [key1.id, key3.id, key2.id, revoked_older_created.id, revoked_newer_created.id],
        )

        get "/admin/api/keys.json", params: { order: "created_at" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [key2.id, key3.id, key1.id, revoked_newer_created.id, revoked_older_created.id],
        )
      end

      it "preserves sort params across pagination" do
        key1.update_columns(last_used_at: nil)
        key2.update_columns(last_used_at: 3.days.ago)
        key3.update_columns(last_used_at: 1.day.ago)

        get "/admin/api/keys.json", params: { order: "last_used_at", asc: true, limit: 2 }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq([key1.id, key2.id])

        get response.parsed_body.fetch("load_more_keys")

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq([key3.id])
        expect(response.parsed_body["load_more_keys"]).to be_nil
      end

      it "returns 400 for an invalid order param" do
        get "/admin/api/keys.json", params: { order: "invalid" }

        expect(response.status).to eq(400)
      end

      it "exposes compact ip_access without raw allowlist fields or N+1 queries" do
        restricted = Fabricate(:api_key, allowed_ips: %w[192.0.2.1])
        blocked = Fabricate(:api_key, allowed_ips: [], allowed_ips_include_default: false)
        invalid = Fabricate(:api_key)
        invalid.update_column(:allowed_ips, [nil])

        queries = track_sql_queries { get "/admin/api/keys.json" }

        expect(response.status).to eq(200)
        rows = response.parsed_body["keys"].index_by { |row| row["id"] }
        expect(rows[key1.id]["ip_access"]).to eq("any")
        expect(rows[restricted.id]["ip_access"]).to eq("restricted")
        expect(rows[blocked.id]["ip_access"]).to eq("blocked")
        expect(rows[invalid.id]["ip_access"]).to eq("blocked")

        rows.each_value do |row|
          expect(row).not_to include(
            "allowed_ips",
            "default_allowed_ips",
            "allowed_ips_include_default",
            "allowed_ips_invalid",
            "default_allowed_ips_invalid",
          )
        end

        expect(queries.grep(/\bFROM "?api_keys\b/i).size).to eq(2)
      end

      it "paginates visible active keys using defaults but counts hidden keys for confirmation" do
        combined =
          Fabricate(:api_key, allowed_ips: %w[192.0.2.1], allowed_ips_include_default: true)
        Fabricate(:api_key, allowed_ips: %w[192.0.2.1])
        Fabricate(:api_key, revoked_at: 1.hour.ago)
        Fabricate(:api_key).update_column(:expires_at, 1.minute.ago)
        Fabricate(:api_key, hidden: true)

        get "/admin/api/keys.json", params: { uses_default: "true", limit: 2 }

        expect(response.status).to eq(200)
        expect(response.parsed_body["total_rows_keys"]).to eq(4)
        expect(response.parsed_body["total_keys_using_default"]).to eq(5)
        expect(response.parsed_body["keys"].pluck("id")).to eq([combined.id, key3.id])

        get response.parsed_body.fetch("load_more_keys")

        expect(response.parsed_body["keys"].pluck("id")).to eq([key2.id, key1.id])
        expect(response.parsed_body["load_more_keys"]).to be_nil

        get "/admin/api/keys.json", params: { uses_default: "true", limit: 0 }
        expect(response.parsed_body).to include("keys" => [], "total_keys_using_default" => 5)
      end

      it "combines uses_default=true with username, ignores false, and rejects invalid values" do
        Fabricate(:api_key, user: admin, allowed_ips: %w[192.0.2.1])

        get "/admin/api/keys.json", params: { uses_default: "true", username: admin.username }
        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to contain_exactly(key3.id, key2.id)

        get "/admin/api/keys.json", params: { uses_default: "false" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["total_rows_keys"]).to eq(4)

        get "/admin/api/keys.json", params: { uses_default: "bogus" }
        expect(response.status).to eq(400)
        expect(response.parsed_body["error_type"]).to eq("invalid_parameters")
      end
    end

    shared_examples "keys inaccessible" do
      it "denies keys access with a 404 response" do
        get "/admin/api/keys.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(response.parsed_body["keys"]).to be_nil
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "keys inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "keys inaccessible"
    end
  end

  describe "#show" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns key successfully" do
        get "/admin/api/keys/#{key1.id}.json"

        expect(response.status).to eq(200)
        data = response.parsed_body["key"]
        expect(data["id"]).to eq(key1.id)
        expect(data["key"]).to eq(nil)
        expect(data["truncated_key"]).to eq(key1.key[0..3])
        expect(data["description"]).to eq("my key")
        expect(data["allowed_ips"]).to eq(["default"])
        expect(data["default_allowed_ips"]).to eq(%w[0.0.0.0/0 ::/0])
      end

      it "flags stored entries that failed the inet cast" do
        key = Fabricate(:api_key)
        key.update_column(:allowed_ips, [nil])

        get "/admin/api/keys/#{key.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips_invalid"]).to eq(true)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(["default"])
      end

      it "flags a configured site-wide default with no parseable entries" do
        allow(SiteSetting).to receive(:api_key_default_allowed_ips).and_return("garbage")

        get "/admin/api/keys/#{key1.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["default_allowed_ips_invalid"]).to eq(true)
        expect(response.parsed_body["key"]["default_allowed_ips"]).to eq([])
      end
    end

    shared_examples "key inaccessible" do
      it "denies key access with a 404 response" do
        get "/admin/api/keys/#{key1.id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(response.parsed_body["key"]).to be_nil
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "key inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "key inaccessible"
    end
  end

  describe "#update" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      let(:restricted_key) { Fabricate(:api_key, allowed_ips: %w[192.0.2.0/24]) }

      def update_ips(allowed_ips)
        put "/admin/api/keys/#{restricted_key.id}.json",
            params: {
              key: {
                allowed_ips:,
              },
            },
            as: :json
      end

      it "allows updating the description" do
        original_key = restricted_key.key

        put "/admin/api/keys/#{restricted_key.id}.json",
            params: {
              key: {
                description: "my new description",
                key: "overridekey",
              },
            }
        expect(response.status).to eq(200)

        restricted_key.reload
        expect(restricted_key.description).to eq("my new description")
        expect(restricted_key.key).to eq(original_key)
        expect(restricted_key.allowed_ips_acl).to eq(%w[192.0.2.0/24])

        expect(UserHistory.last.action).to eq(UserHistory.actions[:api_key_update])
        expect(UserHistory.last.subject).to eq(restricted_key.truncated_key)
      end

      it "returns 400 for invalid payloads" do
        put "/admin/api/keys/#{key1.id}.json", params: { key: "string not a hash" }
        expect(response.status).to eq(400)

        put "/admin/api/keys/#{key1.id}.json", params: {}
        expect(response.status).to eq(400)
      end

      it "locks the key row before replacing and auditing its IP policy" do
        queries = track_sql_queries { update_ips(%w[198.51.100.0/24 default]) }

        expect(response.status).to eq(200)
        expect(queries.grep(/SELECT .*FROM "api_keys".*FOR UPDATE/i)).to have_attributes(size: 1)
        expect(restricted_key.reload.allowed_ips_acl).to eq(%w[198.51.100.0/24 default])
        expect(UserHistory.last.previous_value).to eq("allowed_ips: 192.0.2.0/24")
      end

      it "persists and audits prefix-only CIDR changes" do
        expect { update_ips(%w[192.0.2.0/28]) }.to change(UserHistory, :count).by(1)

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[192.0.2.0/28])
        expect(restricted_key.reload.allowed_ips_acl).to eq(%w[192.0.2.0/28])
        history = UserHistory.last
        expect(history.previous_value).to eq("allowed_ips: 192.0.2.0/24")
        expect(history.new_value).to eq("allowed_ips: 192.0.2.0/28")
      end

      it "accepts a delimited list and audits the case-insensitive default token" do
        update_ips(", 1.2.3.4, 2001:db8::/32 | 2001:db8::1/32 | Default,")

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[1.2.3.4 2001:db8::/32 default])
        expect(restricted_key.reload.allowed_ips_acl).to eq(%w[1.2.3.4 2001:db8::/32 default])
        expect(UserHistory.last.new_value).to eq("allowed_ips: 1.2.3.4, 2001:db8::/32, default")
      end

      it "resets a restricted key to just the site default" do
        update_ips("default")

        expect(response.status).to eq(200)
        expect(restricted_key.reload.allowed_ips_acl).to eq(["default"])
        expect(UserHistory.last.new_value).to eq("allowed_ips: default")
      end

      it "replaces the inherited default with a deny-all ACL for an empty array" do
        put "/admin/api/keys/#{key1.id}.json", params: { key: { allowed_ips: [] } }, as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq([])
        expect(UserHistory.last.previous_value).to eq("allowed_ips: default")
        expect(ApiKey.find(key1.id)).to have_attributes(
          allowed_ips: [],
          allowed_ips_include_default: false,
        )
      end

      it "rejects blank entries rather than clearing the allowlist" do
        ["", " , | ", [""]].each do |input|
          update_ips(input)
          expect(response.status).to eq(400)
          expect(restricted_key.reload.allowed_ips_acl).to eq(%w[192.0.2.0/24])
        end
      end

      it "rejects the whole list and strips control characters from the truncated error" do
        update_ips(["1.2.3.4", "bad\r\n\u202E%{entry}#{"x" * 100}"])

        expect(response.status).to eq(400)
        error = response.parsed_body["errors"].sole
        expect(error).not_to match(/[\r\n\u202E]/)
        expect(error).to include("%{entry}")
        expect(error.length).to be < 150
        expect(restricted_key.reload.allowed_ips_acl).to eq(%w[192.0.2.0/24])
      end

      it "returns a localized JSON error without auditing an oversized allowlist" do
        ips = (0..ApiKey::MAX_ALLOWED_IPS).map { |index| "10.0.#{index / 256}.#{index % 256}" }
        message =
          I18n.t(
            "activerecord.errors.models.api_key.attributes.allowed_ips.too_many",
            count: ApiKey::MAX_ALLOWED_IPS,
          )

        expect {
          put "/admin/api/keys/#{restricted_key.id}",
              params: { key: { allowed_ips: ips } }.to_json,
              headers: {
                "CONTENT_TYPE" => "application/json",
                "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest",
              }
        }.not_to change(UserHistory, :count)

        expect(response.status).to eq(422)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body["errors"]).to eq(
          ["#{ApiKey.human_attribute_name(:allowed_ips)} #{message}"],
        )
        expect(restricted_key.reload.allowed_ips_acl).to eq(%w[192.0.2.0/24])
      end
    end

    shared_examples "key update not allowed" do
      it "prevents key updates with a 404 response" do
        key1.reload
        original_key = key1.key
        original_description = key1.description

        put "/admin/api/keys/#{key1.id}.json",
            params: {
              key: {
                description: "my new description",
                key: "overridekey",
              },
            }

        key1.reload
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(key1.description).to eq(original_description)
        expect(key1.key).to eq(original_key)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "key update not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "key update not allowed"
    end
  end

  describe "#destroy" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "deletes the API key and logs the action" do
        expect(ApiKey.exists?(key1.id)).to eq(true)

        delete "/admin/api/keys/#{key1.id}.json"

        expect(response.status).to eq(200)
        expect(ApiKey.exists?(key1.id)).to eq(false)

        expect(UserHistory.last.action).to eq(UserHistory.actions[:api_key_destroy])
        expect(UserHistory.last.subject).to eq(key1.truncated_key)
      end
    end

    shared_examples "key deletion not allowed" do
      it "prevents key deletion with a 404 response" do
        expect(ApiKey.exists?(key1.id)).to eq(true)

        delete "/admin/api/keys/#{key1.id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(ApiKey.exists?(key1.id)).to eq(true)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "key deletion not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "key deletion not allowed"
    end
  end

  describe "#create" do
    it "requires the acting admin's factor for all-users keys without creating a key yet" do
      sign_in(admin)
      Fabricate(:user_second_factor_totp, user: admin)

      expect do
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "All users, read only",
                 scope_mode: "read_only",
                 scopes: [{ scope_id: "global:read" }],
               },
             },
             xhr: true
      end.not_to change(ApiKey, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["second_factor_challenge_nonce"]).to be_present
    end

    it "shows the expiry in the second-factor description" do
      sign_in(admin)
      Fabricate(:user_second_factor_totp, user: admin)

      post "/admin/api/keys.json",
           params: {
             key: {
               description: "All users",
               expires_at: "2099-01-02T03:04:05Z",
             },
           },
           xhr: true
      get "/session/2fa.json",
          params: {
            nonce: response.parsed_body.fetch("second_factor_challenge_nonce"),
          }

      expect(response.parsed_body["description"]).to eq(
        "#{I18n.t("second_factor_auth.actions.create_api_key.all_users")} #{I18n.t("second_factor_auth.actions.create_api_key.expires", date: "2099-01-02 03:04:05 UTC")}",
      )
    end

    it "only creates the confirmed admin-bound key and returns its secret once" do
      sign_in(admin)
      factor = Fabricate(:user_second_factor_totp, user: admin)
      target = Fabricate(:admin)
      key_path = "/admin/api/keys.json"
      expires_at = 6.months.from_now.change(usec: 0)
      allowed_ips = %w[192.0.2.0/24 default]
      post key_path,
           params: {
             key: {
               username: target.username,
               description: "Private reports",
               allowed_ips:,
               expires_at: expires_at.iso8601,
               scope_mode: "granular",
               scopes: [{ scope_id: "private_messages:list", username: target.username }],
             },
           },
           xhr: true
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

      expect do post key_path, params: { second_factor_nonce: nonce }, xhr: true end.not_to change(
        ApiKey,
        :count,
      )
      expect(response).to have_http_status(:unauthorized)

      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: ROTP::TOTP.new(factor.data).now,
           }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include(
        "callback_path" => key_path,
        "redirect_url" => "/admin/features/developers/api-keys/api-keys/new",
      )

      expect do
        post key_path,
             params: {
               second_factor_nonce: nonce,
               key: {
                 description: "Different key",
                 allowed_ips: [],
               },
             },
             xhr: true
      end.to change(ApiKey, :count).by(1)
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to include("no-store")
      key = ApiKey.with_key(response.parsed_body.fetch("generated_api_key")).sole
      expect(key).to have_attributes(
        user: target,
        created_by: admin,
        description: "Private reports",
      )
      expect(key.expires_at).to eq_time(expires_at)
      expect(response.parsed_body.dig("key", "allowed_ips")).to eq(allowed_ips)
      expect(key.allowed_ips_acl).to eq(allowed_ips)

      expect(key.api_key_scopes.sole).to have_attributes(
        resource: "private_messages",
        action: "list",
        allowed_parameters: {
          "username" => [target.username],
        },
      )

      expect do post key_path, params: { second_factor_nonce: nonce }, xhr: true end.not_to change(
        ApiKey,
        :count,
      )
      expect(response).to have_http_status(:not_found)
      get "/admin/api/keys/#{key.id}.json"
      expect(response.parsed_body.fetch("key")).not_to have_key("key")
    end

    it "does not create a confirmed key whose expiry passed during confirmation" do
      sign_in(admin)
      factor = Fabricate(:user_second_factor_totp, user: admin)
      expires_at = 1.minute.from_now
      post "/admin/api/keys.json",
           params: {
             key: {
               description: "Short lived",
               expires_at: expires_at.iso8601,
             },
           },
           xhr: true
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: ROTP::TOTP.new(factor.data).now,
           }
      expect(response).to have_http_status(:ok)

      freeze_time(expires_at + 1.second)

      expect do
        post "/admin/api/keys.json", params: { second_factor_nonce: nonce }, xhr: true
      end.not_to change(ApiKey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "does not challenge key creation for a non-admin user" do
      sign_in(admin)
      Fabricate(:user_second_factor_totp, user: admin)

      post "/admin/api/keys.json",
           params: {
             key: {
               username: user.username,
               description: "Regular user",
             },
           }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("key", "key")).to be_present
    end

    it "requires a browser session if the authenticating admin has a factor" do
      Fabricate(:user_second_factor_totp, user: admin)
      key = Fabricate(:api_key, user: admin)

      expect do
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "All users",
               },
             },
             headers: {
               "Api-Key" => key.key,
             }
      end.not_to change(ApiKey, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["errors"]).to include(
        I18n.t("second_factor_auth.actions.create_api_key.browser_required"),
      )
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "can create a master key" do
        post "/admin/api/keys.json", params: { key: { description: "master key description" } }
        expect(response.status).to eq(200)

        data = response.parsed_body

        expect(data["key"]["description"]).to eq("master key description")
        expect(data["key"]["allowed_ips"]).to eq(["default"])
        expect(data["key"]["user"]).to eq(nil)
        expect(data["key"]["key"]).to_not eq(nil)
        expect(data["key"]["last_used_at"]).to eq(nil)

        key = ApiKey.find(data["key"]["id"])
        expect(key.description).to eq("master key description")
        expect(key.user).to eq(nil)

        expect(UserHistory.last.action).to eq(UserHistory.actions[:api_key_create])
        expect(UserHistory.last.subject).to eq(key.truncated_key)
      end

      it "creates a key with an expiry" do
        expires_at = 6.months.from_now.change(usec: 0)

        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "expiring key",
                 expires_at: expires_at.iso8601,
               },
             }

        expect(response.status).to eq(200)
        key = ApiKey.find(response.parsed_body.dig("key", "id"))
        expect(key.expires_at).to eq_time(expires_at)
        expect(response.parsed_body.dig("key", "expires_at")).to eq(key.expires_at.as_json)
      end

      it "rejects an expiry that is invalid or in the past" do
        ["next tuesday", "2099-01-02T03:04:05", %w[2099-01-02T03:04:05Z]].each do |expires_at|
          expect {
            post "/admin/api/keys.json", params: { key: { description: "bad expiry", expires_at: } }
          }.not_to change(ApiKey, :count)
          expect(response.status).to eq(400)
        end

        expect {
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "past expiry",
                   expires_at: 1.minute.ago.iso8601,
                 },
               }
        }.not_to change(ApiKey, :count)
        expect(response.status).to eq(422)
      end

      it "creates a key with only the requested addresses" do
        allowed_ips = %w[192.0.2.1 2001:db8::/32]
        post "/admin/api/keys.json", params: { key: { description: "restricted", allowed_ips: } }

        expect(response.status).to eq(200)
        data = response.parsed_body.fetch("key")
        expect(data["allowed_ips"]).to eq(allowed_ips)
        expect(ApiKey.find(data["id"]).allowed_ips_acl).to eq(allowed_ips)
      end

      it "rejects invalid IPs with a localized plain-text error naming the entry" do
        %w[<script>alert(1)</script> fe80::1%eth0].each do |entry|
          params = { key: { description: "restricted", allowed_ips: ["192.0.2.1", entry] } }
          expect { post "/admin/api/keys.json", params: }.not_to change(ApiKey, :count)

          expect(response.status).to eq(400)
          expect(response.parsed_body["error_type"]).to eq("invalid_parameters")
          expect(response.parsed_body["html_message"]).to be_nil
          expect(response.parsed_body["errors"]).to eq(
            [I18n.t("admin.api.errors.invalid_allowed_ip", entry:)],
          )
        end
      end

      it "rejects read-only keys without scopes" do
        expect {
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "read-only key description",
                   scope_mode: "read_only",
                 },
               }
        }.not_to change(ApiKey, :count)

        expect(response.status).to eq(400)
        expect(response.parsed_body["error_type"]).to eq("invalid_parameters")
      end

      it "can create a user-specific key" do
        user = Fabricate(:user)
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "restricted key description",
                 username: user.username,
               },
             }
        expect(response.status).to eq(200)

        data = response.parsed_body

        expect(data["key"]["description"]).to eq("restricted key description")
        expect(data["key"]["user"]["username"]).to eq(user.username)
        expect(data["key"]["key"]).to_not eq(nil)
        expect(data["key"]["last_used_at"]).to eq(nil)

        key = ApiKey.find(data["key"]["id"])
        expect(key.description).to eq("restricted key description")
        expect(key.user.id).to eq(user.id)

        expect(UserHistory.last.action).to eq(UserHistory.actions[:api_key_create])
        expect(UserHistory.last.subject).to eq(key.truncated_key)
      end

      describe "Scopes" do
        it "creates an scope with allowed parameters" do
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "master key description",
                   scopes: [{ scope_id: "topics:write", topic_id: "55" }],
                 },
               }
          expect(response.status).to eq(200)

          data = response.parsed_body
          scope = ApiKeyScope.find_by(api_key_id: data.dig("key", "id"))

          expect(scope.resource).to eq("topics")
          expect(scope.action).to eq("write")
          expect(scope.allowed_parameters["topic_id"]).to contain_exactly("55")
        end

        it "creates a scope with allowed path parameters" do
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "path restricted key",
                   scopes: [{ scope_id: "topics:delete", topic_id: "55" }],
                 },
               }

          expect(response.status).to eq(200)
          scope = ApiKeyScope.find_by(api_key_id: response.parsed_body.dig("key", "id"))
          serialized_scope = response.parsed_body.dig("key", "api_key_scopes", 0)

          expect(scope.allowed_parameters).to eq("topic_id" => ["55"])
          expect(serialized_scope["parameters"]).to eq(["topic_id"])
        end

        it "creates an scope for /logs" do
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "logs",
                   scopes: [{ scope_id: "logs:messages" }],
                 },
               }
          expect(response.status).to eq(200)

          data = response.parsed_body
          scope = ApiKeyScope.find_by(api_key_id: data.dig("key", "id"))

          expect(scope.resource).to eq("logs")
          expect(scope.action).to eq("messages")
          expect(data.dig("key", "api_key_scopes", 0, "parameters")).to eq([])

          api_key = data.dig("key", "key")
          post "/logs/messages.json", headers: { "Api-Key": api_key, "Api-Username": "system" }
          expect(response.status).to eq(200)
        end

        it "allows multiple parameters separated by a comma" do
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "master key description",
                   scopes: [{ scope_id: "topics:write", topic_id: "55,33" }],
                 },
               }
          expect(response.status).to eq(200)

          data = response.parsed_body
          scope = ApiKeyScope.find_by(api_key_id: data.dig("key", "id"))

          expect(scope.allowed_parameters["topic_id"]).to contain_exactly("55", "33")
        end
      end

      it "ignores invalid parameters" do
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "master key description",
                 scopes: [{ scope_id: "topics:write", fake_id: "55" }],
               },
             }

        expect(response.status).to eq(200)

        data = response.parsed_body
        scope = ApiKeyScope.find_by(api_key_id: data.dig("key", "id"))

        expect(scope.allowed_parameters["fake_id"]).to be_nil
      end

      it "fails when the scope is invalid" do
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "master key description",
                 scopes: [{ scope_id: "something:else" }],
               },
             }

        expect(response.status).to eq(400)
      end
    end

    shared_examples "key creation not allowed" do
      it "prevents key creation with a 404 response" do
        post "/admin/api/keys.json", params: { key: { description: "master key description" } }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(response.parsed_body["key"]).to be_nil
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "key creation not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "key creation not allowed"
    end
  end

  describe "#revoke and #undo_revoke" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "revokes a key whose stored allowlist is invalid (legacy rows stay repairable)" do
        key = Fabricate(:api_key)
        key.update_column(:allowed_ips, [nil])

        post "/admin/api/keys/#{key.id}/revoke.json"

        expect(response.status).to eq(200)
        expect(key.reload.revoked_at).to be_present
      end

      it "works correctly" do
        post "/admin/api/keys/#{key1.id}/revoke.json"
        expect(response.status).to eq 200

        key1.reload
        expect(key1.revoked_at).to_not eq(nil)
        expect(UserHistory.last.action).to eq(UserHistory.actions[:api_key_update])
        expect(UserHistory.last.subject).to eq(key1.truncated_key)
        expect(UserHistory.last.details).to eq(I18n.t("staff_action_logs.api_key.revoked"))

        post "/admin/api/keys/#{key1.id}/undo-revoke.json"
        expect(response.status).to eq 200

        key1.reload
        expect(key1.revoked_at).to eq(nil)
        expect(UserHistory.last.action).to eq(UserHistory.actions[:api_key_update])
        expect(UserHistory.last.subject).to eq(key1.truncated_key)
        expect(UserHistory.last.details).to eq(I18n.t("staff_action_logs.api_key.restored"))
      end
    end

    it "keeps an expired key expired when restoring it" do
      sign_in(admin)
      key1.update_columns(revoked_at: 1.hour.ago, expires_at: 1.minute.ago)

      post "/admin/api/keys/#{key1.id}/undo-revoke.json"

      expect(response.status).to eq(200)
      expect(key1.reload).to have_attributes(revoked_at: nil, expired?: true)
      expect(ApiKey.active).not_to include(key1)
    end

    it "requires the actor's factor to restore a privileged key and scopes the confirmation to that key" do
      sign_in(admin)
      factor = Fabricate(:user_second_factor_totp, user: admin)
      key1.update!(revoked_at: 1.hour.ago)
      key2.update!(revoked_at: 1.hour.ago)
      restore_path = "/admin/api/keys/#{key1.id}/undo-revoke.json"

      post restore_path,
           xhr: true,
           params: {
             return_to: "list",
             filters: {
               username: " #{admin.username} ",
               created_by_id: " ",
               created_from: "",
               created_through: " ",
             },
           }
      expect(response).to have_http_status(:forbidden)
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
      expect(key1.reload.revoked_at).to be_present

      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: ROTP::TOTP.new(factor.data).now,
           }
      expect(response).to have_http_status(:ok)

      post "/admin/api/keys/#{key2.id}/undo-revoke.json", params: { second_factor_nonce: nonce }
      expect(response).to have_http_status(:not_found)
      expect(key2.reload.revoked_at).to be_present

      post restore_path, params: { second_factor_nonce: nonce }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).not_to have_key("generated_api_key")
      expect(response.parsed_body.fetch("redirect_url")).to eq(
        "/admin/features/developers/api-keys/api-keys?username=#{admin.username}",
      )
      expect(key1.reload.revoked_at).to be_nil
    end

    it "refuses to restore a key if its target changed after the challenge" do
      sign_in(admin)
      factor = Fabricate(:user_second_factor_totp, user: admin)
      key2.update!(revoked_at: 1.hour.ago)
      restore_path = "/admin/api/keys/#{key2.id}/undo-revoke.json"
      post restore_path, xhr: true
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: ROTP::TOTP.new(factor.data).now,
           }
      expect(response).to have_http_status(:ok)
      key2.update!(user: nil)

      post restore_path, params: { second_factor_nonce: nonce }
      expect(response).to have_http_status(:forbidden)
      expect(key2.reload.revoked_at).to be_present
    end

    shared_examples "key revocation/revocation undoing not allowed" do
      it "prevents revoking/un-revoking key with a 404 response" do
        key1.reload
        post "/admin/api/keys/#{key1.id}/revoke.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(key1.revoked_at).to eq(nil)

        post "/admin/api/keys/#{key1.id}/undo-revoke.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(key1.revoked_at).to eq(nil)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "key revocation/revocation undoing not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "key revocation/revocation undoing not allowed"
    end
  end

  describe "#scopes" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "includes scopes" do
        get "/admin/api/keys/scopes.json"

        scopes = response.parsed_body["scopes"]
        # Plugins loaded in the same run add their own resources.
        plugin_resources =
          DiscoursePluginRegistry.api_key_scope_mappings.flat_map { it.keys.map(&:to_s) }

        expect(scopes.keys - plugin_resources).to contain_exactly(
          "topics",
          "users",
          "email",
          "posts",
          "private_messages",
          "revisions",
          "tags",
          "tag_groups",
          "uploads",
          "user_status",
          "global",
          "badges",
          "groups",
          "categories",
          "search",
          "invites",
          "wordpress",
          "logs",
        )

        topic_delete_scope = scopes["topics"].find { it["key"] == "delete" }
        topic_update_scope = scopes["topics"].find { it["key"] == "update" }
        topic_write_scope = scopes["topics"].find { it["key"] == "write" }
        global_read_scope = scopes["global"].find { it["key"] == "read" }

        expect(topic_delete_scope).to include("params" => ["topic_id"])
        expect(topic_update_scope).to include("params" => %w[category_id topic_id])
        expect(topic_write_scope).to include("params" => ["topic_id"])
        expect(global_read_scope).to include("params" => nil)
        expect(topic_delete_scope).not_to have_key("path_params")

        topic_routes = [
          "/t/:id (GET)",
          "/t/external_id/:external_id (GET)",
          "/t/:slug/:topic_id/print (GET)",
          "/t/:slug/:topic_id/summary (GET)",
          "/t/:topic_id/summary (GET)",
          "/t/:topic_id/:post_number (GET)",
          "/t/:topic_id/last (GET)",
          "/t/:slug/:topic_id.rss (GET)",
          "/t/:slug/:topic_id (GET)",
          "/t/:slug/:topic_id/:post_number (GET)",
          "/t/:slug/:topic_id/last (GET)",
          "/t/:topic_id/posts (GET)",
          "/latest.rss (GET)",
          "/t/:topic_id/recover (PUT)",
        ]

        topic_routes.each do |route|
          expect(scopes["topics"].any? { |h| h["urls"].include?(route) }).to be_truthy
        end

        expect(scopes["posts"].any? { |h| h["urls"].include?("/posts (GET)") }).to be_truthy
        expect(scopes["posts"].any? { |h| h["urls"].include?("/private-posts (GET)") }).to be_truthy
        expect(
          scopes["posts"].any? { |h| h["urls"].include?("/posts/:post_id/recover (PUT)") },
        ).to be_truthy

        expect(
          scopes["revisions"].any? do |h|
            h["urls"].include?("/posts/:post_id/revisions/permanently_delete (DELETE)")
          end,
        ).to be_truthy

        expect(scopes["users"].find { it["key"] == "update" }["urls"]).to contain_exactly(
          "/users/:username (PUT)",
          "/users/:username/preferences/badge_title (PUT)",
          "/users/:username/preferences/avatar/pick (PUT)",
          "/users/:username/preferences/avatar/select (PUT)",
          "/users/:username/feature-topic (PUT)",
          "/users/:username/clear-featured-topic (PUT)",
          "/u/:username (PUT)",
          "/u/:username/preferences/badge_title (PUT)",
          "/u/:username/preferences/avatar/pick (PUT)",
          "/u/:username/preferences/avatar/select (PUT)",
          "/u/:username/feature-topic (PUT)",
          "/u/:username/clear-featured-topic (PUT)",
        )

        expect(
          scopes["logs"].any? { |h| h["urls"].include?("/logs/messages.json (POST)") },
        ).to be_truthy
      end

      it "includes the formatted site default for new keys" do
        SiteSetting.api_key_default_allowed_ips = "9.9.9.9|2001:db8::/32"

        get "/admin/api/keys/scopes.json"

        expect(response.parsed_body["default_allowed_ips"]).to eq(%w[9.9.9.9 2001:db8::/32])
        expect(response.parsed_body["default_allowed_ips_invalid"]).to eq(false)
      end
    end

    shared_examples "key scopes inaccessible" do
      it "denies key scopes access with a 404 response" do
        get "/admin/api/keys/scopes.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(response.parsed_body["scopes"]).to be_nil
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "key scopes inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "key scopes inaccessible"
    end
  end
end
