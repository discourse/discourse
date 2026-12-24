# frozen_string_literal: true

RSpec.describe CalendarSubscriptionsController do
  fab!(:user)

  describe "#show" do
    it "requires login" do
      get "/calendar-subscriptions.json"
      expect(response.status).to eq(403)
    end

    it "returns has_subscription: false when no key exists" do
      sign_in(user)
      get "/calendar-subscriptions.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["has_subscription"]).to eq(false)
    end

    it "returns has_subscription: true when an active key exists" do
      sign_in(user)
      post "/calendar-subscriptions.json"

      get "/calendar-subscriptions.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["has_subscription"]).to eq(true)
    end

    it "returns available feed names" do
      sign_in(user)
      get "/calendar-subscriptions.json"
      expect(response.parsed_body["feeds"]).to include("bookmarks")
    end
  end

  describe "#create" do
    it "requires login" do
      post "/calendar-subscriptions.json"
      expect(response.status).to eq(403)
    end

    it "lets a shadow revoke a subscription but not regenerate it" do
      SiteSetting.allow_anonymous_mode = true
      master = Fabricate(:user, trust_level: TrustLevel[1])
      sign_in_and_switch_to_anonymous_mode(master)
      shadow = master.shadow_user
      key = Fabricate(:bookmarks_calendar_user_api_key, user: shadow)
      SiteSetting.allow_anonymous_mode = false

      expect { post "/calendar-subscriptions.json" }.not_to change { shadow.user_api_keys.count }
      expect(response.status).to eq(403)
      expect(key.reload.revoked_at).to be_nil

      delete "/calendar-subscriptions.json"
      expect(response.status).to eq(204)
      expect(key.reload.revoked_at).to be_present
    end

    it "does not issue a key once a password change revokes the session mid-request" do
      sign_in(user)
      allow_any_instance_of(CalendarSubscriptionsController).to receive(
        :build_scopes,
      ).and_wrap_original do |original|
        user.reload.update!(password: "a-new-secure-password")
        original.call
      end

      expect { post "/calendar-subscriptions.json" }.not_to change { UserApiKey.count }
      expect(response.status).to eq(403)
    end

    it "creates a key and returns bookmarks URL" do
      sign_in(user)
      post "/calendar-subscriptions.json"
      expect(response.status).to eq(200)

      body = response.parsed_body
      expect(body["key"]).to be_present
      expect(body["urls"]["bookmarks"]).to include("/u/#{user.username_lower}/bookmarks.ics")
      expect(body["urls"]["bookmarks"]).to include("user_api_key=#{body["key"]}")
    end

    it "creates a UserApiKey with bookmarks_calendar scope" do
      sign_in(user)
      post "/calendar-subscriptions.json"

      api_key =
        UserApiKey.joins(:client).find_by(
          user_id: user.id,
          user_api_key_clients: {
            client_id: CalendarSubscriptionsController::CLIENT_ID,
          },
        )
      expect(api_key).to be_present
      expect(api_key.scopes.map(&:name)).to include("bookmarks_calendar")
    end

    it "revokes existing key when creating a new one" do
      sign_in(user)

      post "/calendar-subscriptions.json"
      first_key_hash =
        UserApiKey
          .joins(:client)
          .find_by(
            user_id: user.id,
            user_api_key_clients: {
              client_id: CalendarSubscriptionsController::CLIENT_ID,
            },
          )
          .key_hash

      post "/calendar-subscriptions.json"

      old_key = UserApiKey.find_by(key_hash: first_key_hash)
      expect(old_key.revoked_at).to be_present

      new_key =
        UserApiKey
          .active
          .joins(:client)
          .find_by(
            user_id: user.id,
            user_api_key_clients: {
              client_id: CalendarSubscriptionsController::CLIENT_ID,
            },
          )
      expect(new_key).to be_present
      expect(new_key.key_hash).not_to eq(first_key_hash)
    end

    context "with plugin feeds registered" do
      let(:feed_entry) do
        {
          name: "test_feed",
          scope: "bookmarks_calendar",
          description_key: "test.description",
          url: ->(base_url, _user, key) { "#{base_url}/test.ics?user_api_key=#{key}" },
        }
      end

      let(:plugin) { Plugin::Instance.new }

      before { DiscoursePluginRegistry.register_calendar_subscription_feed(feed_entry, plugin) }

      after do
        DiscoursePluginRegistry._raw_calendar_subscription_feeds.reject! do |h|
          h[:value] == feed_entry
        end
      end

      it "includes plugin feed URLs" do
        sign_in(user)
        post "/calendar-subscriptions.json"

        body = response.parsed_body
        expect(body["urls"]["test_feed"]).to include("/test.ics")
        expect(body["urls"]["bookmarks"]).to be_present
      end
    end

    context "with plugin feeds referencing unregistered scopes" do
      let(:feed_entry) do
        {
          name: "bad_feed",
          scope: "nonexistent_scope",
          description_key: "test.description",
          url: ->(base_url, _user, key) { "#{base_url}/test.ics?user_api_key=#{key}" },
        }
      end

      let(:plugin) { Plugin::Instance.new }

      before { DiscoursePluginRegistry.register_calendar_subscription_feed(feed_entry, plugin) }

      after do
        DiscoursePluginRegistry._raw_calendar_subscription_feeds.reject! do |h|
          h[:value] == feed_entry
        end
      end

      it "skips the unknown scope and still creates the key" do
        sign_in(user)
        post "/calendar-subscriptions.json"
        expect(response.status).to eq(200)

        api_key =
          UserApiKey.joins(:client).find_by(
            user_id: user.id,
            user_api_key_clients: {
              client_id: CalendarSubscriptionsController::CLIENT_ID,
            },
          )
        expect(api_key.scopes.map(&:name)).to eq(["bookmarks_calendar"])
      end
    end

    describe "revocation after a feed request re-homes the key" do
      fab!(:bookmark) { Fabricate(:bookmark, user: user, name: "Private reminder") }

      let(:feed_path) { "/u/#{user.username_lower}/bookmarks.ics" }

      def fetch_feed(key, client_id: nil)
        headers = client_id ? { "User-Api-Client-Id" => client_id } : {}
        get feed_path, params: { user_api_key: key }, headers: headers
      end

      def clear_session
        cookies.to_hash.each_key { |name| cookies.delete(name) }
      end

      def subscription
        @subscription ||=
          begin
            sign_in(user)
            post "/calendar-subscriptions.json"
            expect(response.status).to eq(200)
            body = response.parsed_body
            clear_session
            body
          end
      end

      it "revokes the key even after the URL holder re-homed it with a client id header" do
        fetch_feed(subscription["key"], client_id: "calendar-reader")
        expect(response.status).to eq(200)
        expect(response.body).to include("Private reminder")
        expect(user.user_api_keys.sole.client.client_id).to eq("calendar-reader")

        sign_in(user)
        delete "/calendar-subscriptions.json"
        expect(response.status).to eq(204)

        get "/calendar-subscriptions.json"
        expect(response.parsed_body["has_subscription"]).to eq(false)

        clear_session
        fetch_feed(subscription["key"])
        expect(response.status).to eq(403)
        expect(response.body).not_to include("Private reminder")
      end

      it "revokes the old key on regenerate even after the URL holder re-homed it" do
        fetch_feed(subscription["key"], client_id: "calendar-reader")
        expect(response.status).to eq(200)

        sign_in(user)
        post "/calendar-subscriptions.json"
        expect(response.status).to eq(200)
        new_key = response.parsed_body["key"]
        expect(new_key).not_to eq(subscription["key"])

        clear_session
        fetch_feed(subscription["key"])
        expect(response.status).to eq(403)

        fetch_feed(new_key)
        expect(response.status).to eq(200)
      end

      it "revokes every calendar key, including one left behind by an earlier re-home" do
        subscription_key = subscription["key"]
        stale_client =
          UserApiKeyClient.create!(client_id: "calendar-reader", application_name: "Reader")
        stale_key = Fabricate(:bookmarks_calendar_user_api_key, user: user, client: stale_client)

        sign_in(user)
        delete "/calendar-subscriptions.json"
        expect(response.status).to eq(204)
        clear_session

        fetch_feed(subscription_key)
        expect(response.status).to eq(403)

        fetch_feed(stale_key.key)
        expect(response.status).to eq(403)
      end

      it "keeps reporting and serving the subscription while the key is not revoked" do
        fetch_feed(subscription["key"], client_id: "calendar-reader")
        expect(response.status).to eq(200)

        sign_in(user)
        get "/calendar-subscriptions.json"
        expect(response.parsed_body["has_subscription"]).to eq(true)
        clear_session

        fetch_feed(subscription["key"])
        expect(response.status).to eq(200)
        expect(response.body).to include("Private reminder")
      end
    end
  end

  describe "#destroy" do
    it "requires login" do
      delete "/calendar-subscriptions.json"
      expect(response.status).to eq(403)
    end

    it "revokes the existing subscription key" do
      sign_in(user)
      post "/calendar-subscriptions.json"
      expect(response.status).to eq(200)

      delete "/calendar-subscriptions.json"
      expect(response.status).to eq(204)

      get "/calendar-subscriptions.json"
      expect(response.parsed_body["has_subscription"]).to eq(false)
    end

    it "succeeds even when no key exists" do
      sign_in(user)
      delete "/calendar-subscriptions.json"
      expect(response.status).to eq(204)
    end
  end
end
