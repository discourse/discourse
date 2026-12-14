# frozen_string_literal: true

RSpec.describe PushNotificationController do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[1]) }

  let(:subscription) do
    {
      endpoint: "https://fcm.googleapis.com/fcm/send/endpoint",
      keys: {
        p256dh: "256dh",
        auth: "auth",
      },
    }
  end

  context "when logged out" do
    it "does not allow subscribing" do
      post "/push_notifications/subscribe.json",
           params: {
             username: "test",
             subscription:,
             send_confirmation: false,
           }

      expect(response.status).to eq(403)
    end
  end

  context "when logged in" do
    before { sign_in(user) }

    describe "POST /push_notifications/renew" do
      let(:replacement) { subscription.merge(endpoint: "https://push.example/new") }

      def renew(replacement)
        post "/push_notifications/renew.json",
             params: {
               old_endpoint: subscription[:endpoint],
               subscription: replacement,
             },
             as: :json
      end

      before { post "/push_notifications/subscribe.json", params: { subscription: } }

      it "rotates an endpoint belonging to the current login" do
        renew(replacement)

        expect(response).to have_http_status(:no_content)
        row = user.push_subscriptions.sole
        expect(row.parsed_data).to eq(replacement.deep_stringify_keys)
        expect(row.user_auth_token_id).to eq(user.user_auth_tokens.sole.id)
      end

      it "preserves a newer opt-in when an earlier opt-out arrives late" do
        post "/push_notifications/subscribe.json", params: { subscription:, new_opt_in: true }
        first = response.parsed_body.fetch("opt_in_id")
        post "/push_notifications/subscribe.json",
             params: {
               subscription: replacement,
               new_opt_in: true,
             }
        expect(response.parsed_body.fetch("opt_in_id")).not_to eq(first)
        expect(response).to have_http_status(:ok)

        post "/push_notifications/unsubscribe.json",
             params: {
               current_session: "true",
               opt_in_id: first,
             }

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body.fetch("opt_in_id")).to eq(
          user.push_subscriptions.reload.sole.opt_in_id,
        )
        expect(user.push_subscriptions.reload.sole.parsed_data["endpoint"]).to eq(
          replacement[:endpoint],
        )
      end

      it "preserves a newer opt-in on the same endpoint through resync and renewal" do
        post "/push_notifications/subscribe.json", params: { subscription:, new_opt_in: true }
        generation = response.parsed_body.fetch("opt_in_id")
        expect(generation).to be_present
        post "/push_notifications/subscribe.json",
             params: {
               subscription:,
               send_confirmation: false,
             }
        expect(response.parsed_body.fetch("opt_in_id")).to eq(generation)
        renew(replacement)

        post "/push_notifications/unsubscribe.json", params: { current_session: "true" }
        expect(response).to have_http_status(:conflict)
        expect(user.push_subscriptions.reload.sole.parsed_data["endpoint"]).to eq(
          replacement[:endpoint],
        )

        post "/push_notifications/unsubscribe.json",
             params: {
               current_session: "true",
               opt_in_id: generation,
             }
        expect(response).to have_http_status(:no_content)
        expect(user.push_subscriptions.reload).to be_empty
      end

      it "rejects a pending renewal after this login opted out without a browser endpoint" do
        post "/push_notifications/unsubscribe.json", params: { current_session: "true" }
        expect(response).to have_http_status(:no_content)

        renew(replacement)

        expect(response).to have_http_status(:no_content)
        expect(user.push_subscriptions.reload).to be_empty
      end

      it "removes a completed renewal while preserving another login's subscription" do
        previous = user.push_subscriptions.sole
        reset!
        sign_in(user)
        post "/push_notifications/subscribe.json", params: { subscription: replacement }
        expect(response).to have_http_status(:ok)
        post "/push_notifications/renew.json",
             params: {
               old_endpoint: replacement[:endpoint],
               subscription: replacement.merge(endpoint: "https://push.example/rotated"),
             },
             as: :json
        expect(response).to have_http_status(:no_content)

        post "/push_notifications/unsubscribe.json", params: { current_session: "true" }

        expect(response).to have_http_status(:no_content)
        expect(user.push_subscriptions.reload).to contain_exactly(previous)
      end

      it "waits for page registration when the provider already expired the old endpoint" do
        user.push_subscriptions.sole.destroy!
        renew(replacement)

        expect(response).to have_http_status(:no_content)
        expect(user.push_subscriptions.reload).to be_empty

        post "/push_notifications/subscribe.json", params: { subscription: replacement }

        expect(response).to have_http_status(:ok)
        expect(user.push_subscriptions.reload.sole.parsed_data).to eq(
          replacement.deep_stringify_keys,
        )
      end

      it "refreshes the keys when the endpoint is unchanged" do
        rotated = subscription.merge(keys: { p256dh: "new-key", auth: "new-auth" })
        renew(rotated)

        expect(response).to have_http_status(:no_content)
        expect(user.push_subscriptions.sole.parsed_data).to eq(rotated.deep_stringify_keys)
      end

      it "ignores renewal after switching accounts" do
        other_user = Fabricate(:user)
        sign_out
        sign_in(other_user)
        renew(replacement)

        expect(response).to have_http_status(:no_content)
        expect(other_user.push_subscriptions).to be_empty
      end

      it "ignores an endpoint belonging to another login for the same account" do
        old = user.push_subscriptions.sole
        reset!
        sign_in(user)
        renew(replacement)

        expect(response).to have_http_status(:no_content)
        expect(user.push_subscriptions.reload).to contain_exactly(old)
        expect(old.reload.parsed_data).to eq(subscription.deep_stringify_keys)
      end
    end

    it "rejects missing, blank, and non-string endpoints without storing subscriptions" do
      [nil, "", " ", 1, false, true, [], {}].each do |endpoint|
        post "/push_notifications/subscribe.json",
             params: {
               subscription: {
                 endpoint: endpoint,
                 keys: {
                   p256dh: "key",
                   auth: "auth",
                 },
               },
               send_confirmation: false,
             },
             as: :json

        expect(response.status).to eq(400)
        expect(user.push_subscriptions).to be_empty
      end

      post "/push_notifications/subscribe.json",
           params: {
             subscription: {
               keys: {
                 p256dh: "key",
                 auth: "auth",
               },
             },
           },
           as: :json

      expect(response.status).to eq(400)
      expect(user.push_subscriptions).to be_empty
    end

    it "rejects malformed unsubscribe endpoints without deleting valid subscriptions" do
      existing = Fabricate(:push_subscription, user: user)
      [nil, "", " ", 1, false, true, [], {}].each do |endpoint|
        post "/push_notifications/unsubscribe.json",
             params: {
               subscription: {
                 endpoint: endpoint,
                 keys: {
                   p256dh: "key",
                   auth: "auth",
                 },
               },
             },
             as: :json

        expect(response.status).to eq(400)
        expect(user.push_subscriptions).to contain_exactly(existing)
      end
    end

    it "rejects subscriptions containing null bytes" do
      post "/push_notifications/subscribe.json",
           params: {
             subscription: {
               endpoint: "https://fcm.googleapis.com/fcm/send/abc",
               keys: {
                 p256dh: "256dh",
                 auth: "a\u0000",
               },
             },
             send_confirmation: false,
           },
           as: :json

      expect(response.status).to eq(400)
      expect(user.push_subscriptions).to be_empty
    end

    it "registers, renews and removes long opaque endpoints" do
      original = subscription.merge(endpoint: "https://push.example/".ljust(4096, "a"))
      replacement = subscription.merge(endpoint: "https://push.example/".ljust(4096, "b"))
      post "/push_notifications/subscribe.json", params: { subscription: original }
      expect(response).to have_http_status(:ok)

      post "/push_notifications/renew.json",
           params: {
             old_endpoint: original[:endpoint],
             subscription: replacement,
           },
           as: :json
      expect(response).to have_http_status(:no_content)
      expect(user.push_subscriptions.sole.parsed_data).to eq(replacement.deep_stringify_keys)

      post "/push_notifications/unsubscribe.json", params: { subscription: replacement }
      expect(response).to have_http_status(:ok)
      expect(user.push_subscriptions.reload).to be_empty
    end

    it "subscribes the user" do
      post "/push_notifications/subscribe.json",
           params: {
             username: user.username,
             subscription:,
             send_confirmation: false,
           }

      expect(response.status).to eq(200)
      expect(user.push_subscriptions.sole.user_auth_token_id).to eq(user.user_auth_tokens.sole.id)
    end

    it "registers the shadow, not the master, when browsing anonymously" do
      SiteSetting.allow_anonymous_mode = true
      SiteSetting.anonymous_posting_allowed_groups = Group::AUTO_GROUPS[:trust_level_1].to_s
      post "/u/toggle-anon.json"
      expect(response.status).to eq(200)

      post "/push_notifications/subscribe.json", params: { subscription: }

      expect(response.status).to eq(200)
      shadow = user.shadow_user
      expect(shadow.push_subscriptions.sole.user_auth_token_id).to eq(
        shadow.user_auth_tokens.sole.id,
      )
      expect(user.push_subscriptions).to be_empty
    end

    it "does not register new push subscriptions using an external polling credential" do
      token = user.user_auth_tokens.sole
      key = Auth::DefaultCurrentUserProvider.store_shared_session_key(token, user)
      reset!
      headers = { "HTTP_X_SHARED_SESSION_KEY" => key }
      get "/session/current.json", headers: headers
      expect(response.parsed_body.dig("current_user", "id")).to eq(user.id)

      post "/push_notifications/subscribe.json", headers: headers, params: { subscription: }

      expect(response.status).to eq(403)
      expect(user.push_subscriptions).to be_empty
    end

    it "binds a matching legacy subscription and repairs duplicates without sending a confirmation" do
      PushSubscription.create!(user: user, data: subscription.to_json)
      legacy = PushSubscription.create!(user: user, data: subscription.to_json)
      WebPush.expects(:payload_send).never

      post "/push_notifications/subscribe.json", params: { subscription:, send_confirmation: true }

      expect(response.status).to eq(200)
      expect(user.push_subscriptions).to contain_exactly(legacy)
      expect(legacy.reload.user_auth_token_id).to eq(user.user_auth_tokens.sole.id)
    end

    it "moves a matching subscription to the registering login without sending a confirmation" do
      original_token = UserAuthToken.generate!(user_id: user.id)
      existing =
        Fabricate(
          :push_subscription,
          user: user,
          data: subscription.to_json,
          user_auth_token: original_token,
        )
      WebPush.expects(:payload_send).never

      post "/push_notifications/subscribe.json", params: { subscription:, send_confirmation: true }

      expect(response.status).to eq(200)
      original_token.destroy!
      expect(user.push_subscriptions).to contain_exactly(existing)
      expect(existing.reload.user_auth_token_id).to eq(user.user_auth_tokens.sole.id)
    end

    it "does not create duplicate subscriptions" do
      2.times do
        post "/push_notifications/subscribe.json",
             params: {
               username: user.username,
               subscription:,
               send_confirmation: false,
             }
      end

      expect(response.status).to eq(200)
      expect(user.push_subscriptions.count).to eq(1)
    end

    it "leaves another user's subscription for the same endpoint alone" do
      other_user = Fabricate(:user)
      subscription = { endpoint: "endpoint", keys: { p256dh: "256dh", auth: "auth" } }
      existing = PushSubscription.create!(user: other_user, data: subscription.to_json)

      post "/push_notifications/subscribe.json",
           params: {
             subscription: subscription,
             send_confirmation: false,
           }

      expect(response.status).to eq(200)
      expect(user.push_subscriptions.count).to eq(1)
      expect(other_user.push_subscriptions.reload).to contain_exactly(existing)
    end

    it "updates rotated keys on the user's existing subscription" do
      subscription = { endpoint: "endpoint", keys: { p256dh: "old-key", auth: "old-auth" } }
      existing = PushSubscription.create!(user: user, data: subscription.to_json)
      subscription[:keys] = { auth: "new-auth", p256dh: "new-key" }

      post "/push_notifications/subscribe.json",
           params: {
             subscription: subscription,
             send_confirmation: false,
           }

      expect(response.status).to eq(200)
      expect(user.push_subscriptions).to contain_exactly(existing)
      expect(existing.reload.parsed_data).to eq(subscription.deep_stringify_keys)
    end

    it "rate limits registering new subscriptions" do
      RateLimiter.enable

      (PushNotificationPusher::SUBSCRIBE_RATE_LIMIT_PER_HOUR + 1).times do |index|
        post "/push_notifications/subscribe.json",
             params: {
               subscription: {
                 endpoint: "https://fcm.googleapis.com/fcm/send/#{index}",
                 keys: {
                   p256dh: "256dh",
                   auth: "auth",
                 },
               },
               send_confirmation: false,
             }
      end

      expect(response.status).to eq(429)
      expect(user.push_subscriptions.count).to eq(
        PushNotificationPusher::SUBSCRIBE_RATE_LIMIT_PER_HOUR,
      )
    end

    it "unsubscribes an existing subscription" do
      PushSubscription.create!(user: user, data: subscription.to_json)

      post "/push_notifications/unsubscribe.json",
           params: {
             username: user.username,
             subscription:,
           }

      expect(response.status).to eq(200)
      expect(user.push_subscriptions).to eq([])
    end

    it "handles unsubscribing without a subscription" do
      post "/push_notifications/unsubscribe.json",
           params: {
             username: user.username,
             subscription:,
           }

      expect(response.status).to eq(200)
      expect(user.push_subscriptions).to eq([])
    end

    it "unsubscribes by endpoint when the stored keys differ" do
      subscription = { endpoint: "endpoint", keys: { p256dh: "old-key", auth: "old-auth" } }
      PushSubscription.create!(user: user, data: subscription.to_json)
      subscription[:keys] = { p256dh: "new-key", auth: "new-auth" }

      post "/push_notifications/unsubscribe.json", params: { subscription: subscription }

      expect(response.status).to eq(200)
      expect(user.push_subscriptions).to be_empty
    end

    it "leaves another user's subscription for the same endpoint alone when unsubscribing" do
      other_user = Fabricate(:user)
      subscription = { endpoint: "endpoint", keys: { p256dh: "key", auth: "auth" } }
      existing = PushSubscription.create!(user: other_user, data: subscription.to_json)

      post "/push_notifications/unsubscribe.json", params: { subscription: subscription }

      expect(response.status).to eq(200)
      expect(other_user.push_subscriptions.reload).to contain_exactly(existing)
    end
  end
end
