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
      end

      it "includes the formatted site-wide default IPs" do
        SiteSetting.api_key_default_allowed_ips = "9.9.9.9|2001:db8::/32"

        get "/admin/api/keys/#{key1.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["default_allowed_ips"]).to eq(%w[9.9.9.9 2001:db8::/32])
      end

      it "flags stored entries that failed the inet cast" do
        key = Fabricate(:api_key)
        key.update_column(:allowed_ips, [nil])

        get "/admin/api/keys/#{key.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips_invalid"]).to eq(true)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(["default"])
      end

      it "serializes the ACL with the default token" do
        key = Fabricate(:api_key)

        get "/admin/api/keys/#{key.id}.json"
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(["default"])
        expect(response.parsed_body["key"]["default_allowed_ips"]).to eq(%w[0.0.0.0/0 ::/0])

        key.update!(allowed_ips: %w[192.0.2.1], allowed_ips_include_default: true)

        get "/admin/api/keys/#{key.id}.json"
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[192.0.2.1 default])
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

      it "allows updating the description" do
        original_key = key1.key

        put "/admin/api/keys/#{key1.id}.json",
            params: {
              key: {
                description: "my new description",
                key: "overridekey",
              },
            }
        expect(response.status).to eq(200)

        key1.reload
        expect(key1.description).to eq("my new description")
        expect(key1.key).to eq(original_key)

        expect(UserHistory.last.action).to eq(UserHistory.actions[:api_key_update])
        expect(UserHistory.last.subject).to eq(key1.truncated_key)
      end

      it "returns 400 for invalid payloads" do
        put "/admin/api/keys/#{key1.id}.json", params: { key: "string not a hash" }
        expect(response.status).to eq(400)

        put "/admin/api/keys/#{key1.id}.json", params: {}
        expect(response.status).to eq(400)
      end

      it "allows updating allowed_ips" do
        put "/admin/api/keys/#{key1.id}.json",
            params: {
              key: {
                allowed_ips: %w[1.2.3.4 198.51.100.0/24],
              },
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[1.2.3.4 198.51.100.0/24])

        key1.reload
        expect(key1.allowed_ips.map(&:to_cidr_s)).to eq(%w[1.2.3.4 198.51.100.0/24])
      end

      it "rejects more than the maximum number of allowed_ips" do
        key = Fabricate(:api_key)
        ips = (0..ApiKey::MAX_ALLOWED_IPS).map { |i| "10.0.#{i / 256}.#{i % 256}" }

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: ips } }, as: :json

        expect(response.status).to eq(422)
        expect(key.reload.allowed_ips).to be_blank
      end

      it "logs allowed_ips changes as formatted addresses" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json",
            params: {
              key: {
                allowed_ips: %w[1.2.3.4 2001:db8::/32],
              },
            },
            as: :json

        expect(response.status).to eq(200)
        history = UserHistory.last
        expect(history.previous_value).to eq("allowed_ips: 1.2.3.4")
        expect(history.new_value).to eq("allowed_ips: 1.2.3.4, 2001:db8::/32")
      end

      it "rejects unparseable allowed_ips entries" do
        put "/admin/api/keys/#{key1.id}.json", params: { key: { allowed_ips: ["bogus"] } }
        expect(response.status).to eq(400)

        key1.reload
        expect(key1.allowed_ips).to be_blank
      end

      it "stores an empty list as an empty ACL that denies all requests" do
        # Dedicated key: the shared key1 (fab!/let_it_be, refind: false) leaks
        # in-memory attribute state between examples under random ordering.
        key = Fabricate(:api_key)

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: [] } }, as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq([])
        key.reload
        expect(key.allowed_ips).to eq([])
        expect(key.allowed_ips_include_default).to eq(false)
      end

      it "accepts the default token alongside entries, case-insensitively" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json",
            params: {
              key: {
                allowed_ips: %w[2001:db8:42::/64 Default],
              },
            },
            as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[2001:db8:42::/64 default])
        key.reload
        expect(key.allowed_ips.map { ApiKey.format_ip(it) }).to eq(%w[2001:db8:42::/64])
        expect(key.allowed_ips_include_default).to eq(true)
      end

      it "resets a key to the site-wide default with only the default token" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: "default" } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(["default"])
        expect(key.reload.allowed_ips).to eq([])
      end

      it "logs ACL changes including the default token" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json",
            params: {
              key: {
                allowed_ips: %w[default],
              },
            },
            as: :json

        history = UserHistory.last
        expect(history.previous_value).to eq("allowed_ips: 1.2.3.4")
        expect(history.new_value).to eq("allowed_ips: default")
      end

      it "does not touch allowed_ips when updating only the description" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json", params: { key: { description: "just text" } }

        expect(response.status).to eq(200)
        expect(key.reload.allowed_ips.map(&:to_cidr_s)).to eq(["1.2.3.4"])
      end

      it "accepts a delimited string list" do
        put "/admin/api/keys/#{key1.id}.json",
            params: {
              key: {
                allowed_ips: "1.2.3.4, 198.51.100.0/24",
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[1.2.3.4 198.51.100.0/24])
      end

      it "rejects blank array entries as likely mistakes" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: [""] } }

        expect(response.status).to eq(400)
        expect(key.reload.allowed_ips.map(&:to_cidr_s)).to eq(["1.2.3.4"])
      end

      it "rejects blank strings as likely mistakes" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: "" } }

        expect(response.status).to eq(400)
        expect(key.reload.allowed_ips.map(&:to_cidr_s)).to eq(["1.2.3.4"])

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: " , | " } }

        expect(response.status).to eq(400)
        expect(key.reload.allowed_ips.map(&:to_cidr_s)).to eq(["1.2.3.4"])
      end

      it "tolerates stray leading and trailing separators in string input" do
        put "/admin/api/keys/#{key1.id}.json", params: { key: { allowed_ips: ", 1.2.3.4," } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(["1.2.3.4"])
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
        "redirect_url" => "/admin/api/keys/new",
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

      it "can create a key restricted to allowed IPs" do
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "ip restricted key",
                 allowed_ips: %w[1.2.3.4 198.51.100.0/24],
               },
             }
        expect(response.status).to eq(200)

        data = response.parsed_body
        expect(data["key"]["allowed_ips"]).to eq(%w[1.2.3.4 198.51.100.0/24])
        expect(ApiKey.find(data["key"]["id"]).allowed_ips.map(&:to_cidr_s)).to eq(
          %w[1.2.3.4 198.51.100.0/24],
        )
      end

      it "includes the site-wide default when allowed_ips is omitted" do
        post "/admin/api/keys.json", params: { key: { description: "inherits" } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(["default"])
      end

      it "rejects unparseable allowed_ips entries on create" do
        expect {
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "ip restricted key",
                   allowed_ips: ["bogus"],
                 },
               }
        }.not_to change(ApiKey, :count)

        expect(response.status).to eq(400)
        expect(response.parsed_body["error_type"]).to eq("invalid_parameters")
      end

      it "formats IPv6 ranges with their prefix" do
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "v6 key",
                 allowed_ips: ["2001:db8::/32"],
               },
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(["2001:db8::/32"])
      end

      it "rejects zone-id addresses that Postgres would refuse" do
        expect {
          post "/admin/api/keys.json",
               params: {
                 key: {
                   description: "zone key",
                   allowed_ips: ["fe80::1%eth0"],
                 },
               }
        }.not_to change(ApiKey, :count)

        expect(response.status).to eq(400)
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
        "/admin/api/keys?username=#{admin.username}",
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
