# frozen_string_literal: true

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

      it "returns an empty list for an unknown username and ignores blank filters" do
        get "/admin/api/keys.json", params: { username: "missing-account" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"]).to eq([])

        get "/admin/api/keys.json", params: { username: "  " }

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
        revoked_key = Fabricate(:api_key, last_used_at: 1.hour.ago, revoked_at: 1.minute.ago)

        get "/admin/api/keys.json", params: { order: "last_used_at" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [key3.id, key2.id, key1.id, revoked_key.id],
        )

        get "/admin/api/keys.json", params: { order: "last_used_at", asc: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [key1.id, key2.id, key3.id, revoked_key.id],
        )
      end

      it "sorts keys by created_at keeping active keys above revoked keys" do
        key1.update_columns(created_at: 3.days.ago)
        key2.update_columns(created_at: 1.day.ago)
        key3.update_columns(created_at: 2.days.ago)
        revoked_key = Fabricate(:api_key, created_at: 1.hour.ago, revoked_at: 1.minute.ago)

        get "/admin/api/keys.json", params: { order: "created_at", asc: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [key1.id, key3.id, key2.id, revoked_key.id],
        )

        get "/admin/api/keys.json", params: { order: "created_at" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["keys"].pluck("id")).to eq(
          [key2.id, key3.id, key1.id, revoked_key.id],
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
        expect(response.parsed_body["key"]["allowed_ips"]).to eq([])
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
                allowed_ips: %w[1.2.3.4 159.153.0.0/16],
              },
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[1.2.3.4 159.153.0.0/16])

        key1.reload
        expect(key1.allowed_ips.map(&:to_cidr_s)).to eq(%w[1.2.3.4 159.153.0.0/16])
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

      it "clears allowed_ips with an empty list so the site default applies" do
        # Dedicated key: the shared key1 (fab!/let_it_be, refind: false) leaks
        # in-memory attribute state between examples under random ordering.
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: [] } }, as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to be_blank

        expect(key.reload.allowed_ips).to be_blank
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
                allowed_ips: "1.2.3.4, 159.153.0.0/16",
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["key"]["allowed_ips"]).to eq(%w[1.2.3.4 159.153.0.0/16])
      end

      it "rejects blank array entries instead of treating them as a clear" do
        key = Fabricate(:api_key, allowed_ips: %w[1.2.3.4])

        put "/admin/api/keys/#{key.id}.json", params: { key: { allowed_ips: [""] } }

        expect(response.status).to eq(400)
        expect(key.reload.allowed_ips.map(&:to_cidr_s)).to eq(["1.2.3.4"])
      end

      it "rejects blank strings instead of treating them as a clear" do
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

      it "can create a key restricted to allowed IPs" do
        post "/admin/api/keys.json",
             params: {
               key: {
                 description: "ip restricted key",
                 allowed_ips: %w[1.2.3.4 159.153.0.0/16],
               },
             }
        expect(response.status).to eq(200)

        data = response.parsed_body
        expect(data["key"]["allowed_ips"]).to eq(%w[1.2.3.4 159.153.0.0/16])
        expect(ApiKey.find(data["key"]["id"]).allowed_ips.map(&:to_cidr_s)).to eq(
          %w[1.2.3.4 159.153.0.0/16],
        )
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
