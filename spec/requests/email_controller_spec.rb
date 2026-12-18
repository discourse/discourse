# frozen_string_literal: true

RSpec.describe EmailController do
  fab!(:user)
  fab!(:a_post, :post)

  let(:topic) { a_post.topic }
  let(:all_key) { UnsubscribeKey.create_key_for(user, UnsubscribeKey::ALL_TYPE) }
  let(:digest_key) { UnsubscribeKey.create_key_for(user, UnsubscribeKey::DIGEST_TYPE) }
  let(:topic_key) { UnsubscribeKey.create_key_for(user, UnsubscribeKey::TOPIC_TYPE, post: a_post) }

  def enable_mailing_list_mode
    SiteSetting.disable_mailing_list_mode = false
    user.user_option.update_columns(mailing_list_mode: true)
  end

  def watch_category(level = :watching)
    CategoryUser.set_notification_level_for_category(
      user,
      CategoryUser.notification_levels[level],
      topic.category_id,
    )
  end

  def topic_level(topic)
    TopicUser.notification_levels[TopicUser.get(topic, user)&.notification_level]
  end

  describe "#perform_unsubscribe" do
    it "raises not found on invalid key" do
      post "/email/unsubscribe/123.json"
      expect(response.status).to eq(404)
    end

    it "stops all emails, even when another option is invalid" do
      user.user_option.update_columns(
        email_digests: true,
        email_level: UserOption.email_level_types[:always],
        email_messages_level: UserOption.email_level_types[:always],
        mailing_list_mode: true,
        timezone: "Invalid/Timezone",
      )

      post "/email/unsubscribe/#{all_key}", params: { unsubscribe_all: "1" }

      expect(response.status).to eq(302)
      expect(user.user_option.reload).to be_unsubscribed_from_all

      get response.redirect_url
      expect(response.body).to include(user.email)
    end

    it "only stops digests" do
      user.user_option.update_columns(email_digests: true, digest_after_minutes: 10_080)

      post "/email/unsubscribe/#{digest_key}", params: { unsubscribe_type: "1" }

      expect(user.user_option.reload).to have_attributes(
        email_digests: false,
        digest_after_minutes: 10_080,
        unsubscribed_from_all?: false,
      )
    end

    it "changes nothing, and doesn't confirm, when nothing is ticked" do
      user.user_option.update_columns(email_digests: true, digest_after_minutes: 10_080)

      post "/email/unsubscribe/#{digest_key}"

      expect(response).to redirect_to("/")
      expect(user.user_option.reload).to have_attributes(
        email_digests: true,
        digest_after_minutes: 10_080,
      )
    end

    it "keeps the topic unwatched when its category is still watched" do
      watch_category
      Fabricate(
        :topic_user_watching,
        user:,
        topic:,
        notifications_reason_id: TopicUser.notification_reasons[:auto_watch_category],
      )

      post "/email/unsubscribe/#{topic_key}", params: { unwatch_topic: "1" }
      CategoryUser.auto_watch(user_id: user.id)

      expect(topic_level(topic)).to eq(:tracking)
    end

    it "stops watching a category and the topics watched in it" do
      watch_category(:watching_first_post)
      Fabricate(:topic_user_watching, user:, topic:)

      post "/email/unsubscribe/#{topic_key}", params: { unwatch_category: "1" }

      expect(response.status).to eq(302)
      expect(CategoryUser.where(user:)).to be_empty
      expect(topic_level(topic)).to eq(:tracking)
    end

    context "with a one-click unsubscribe" do
      let(:params) { { "List-Unsubscribe": "One-Click" } }

      before { ActionController::Base.allow_forgery_protection = true }
      after { ActionController::Base.allow_forgery_protection = false }

      it "doesn't need a CSRF token, and only stops digests from a digest" do
        user.user_option.update_columns(email_digests: true)

        post "/email/unsubscribe/#{digest_key}", params: params

        expect(response.status).to eq(302)
        expect(user.user_option.reload).to have_attributes(
          email_digests: false,
          unsubscribed_from_all?: false,
        )
      end

      it "still requires a CSRF token for other unsubscribe requests" do
        post "/email/unsubscribe/#{all_key}", params: { unsubscribe_all: "1" }

        expect(response.status).to eq(403)
      end

      it "stops all emails when the key has no type of its own" do
        post "/email/unsubscribe/#{all_key}", params: params

        expect(user.user_option.reload).to be_unsubscribed_from_all
      end

      it "changes nothing when the plugin that sent the email is disabled" do
        key = UnsubscribeKey.create_key_for(user, "disabled_plugin")

        expect { post "/email/unsubscribe/#{key}", params: params }.not_to change {
          user.user_option.reload.attributes
        }
        expect(response.status).to eq(302)
      end

      it "only mutes the topic when nothing is watched" do
        other_topic = Fabricate(:topic, category: topic.category)
        Fabricate(:topic_user_watching, user:, topic: other_topic)

        post "/email/unsubscribe/#{topic_key}", params: params

        expect(topic_level(topic)).to eq(:muted)
        expect(topic_level(other_topic)).to eq(:watching)
      end

      it "stops watching the topic and mailing list mode" do
        enable_mailing_list_mode
        Fabricate(:topic_user_watching, user:, topic:)

        post "/email/unsubscribe/#{topic_key}", params: params

        expect(topic_level(topic)).to eq(:tracking)
        expect(user.user_option.reload).to have_attributes(
          mailing_list_mode: false,
          unsubscribed_from_all?: false,
        )
      end

      it "doesn't mute the topic when turning off mailing list mode is enough" do
        enable_mailing_list_mode

        post "/email/unsubscribe/#{topic_key}", params: params

        expect(user.user_option.reload.mailing_list_mode).to eq(false)
        expect(topic_level(topic)).to be_nil
      end

      it "leaves mailing list mode on for a personal message, as it never sends them" do
        enable_mailing_list_mode
        pm_post = Fabricate(:private_message_post, recipient: user)
        key = UnsubscribeKey.create_key_for(user, UnsubscribeKey::TOPIC_TYPE, post: pm_post)

        post "/email/unsubscribe/#{key}", params: params

        expect(topic_level(pm_post.topic)).to eq(:muted)
        expect(user.user_option.reload.mailing_list_mode).to eq(true)
      end

      it "stops watching the topic's category and tags, even once the topic is deleted" do
        tag = Fabricate(:tag, topics: [topic])
        other_topic = Fabricate(:topic, category: Fabricate(:category), tags: [tag])
        watch_category
        TagUser.change(user.id, tag.id, TagUser.notification_levels[:watching])
        Fabricate(
          :topic_user_watching,
          user:,
          topic: other_topic,
          notifications_reason_id: TopicUser.notification_reasons[:auto_watch_tag],
        )
        key = topic_key
        topic.trash!

        post "/email/unsubscribe/#{key}", params: params

        expect(CategoryUser.where(user:)).to be_empty
        expect(TagUser.where(user:)).to be_empty
        expect(topic_level(other_topic)).to eq(:tracking)

        get response.redirect_url
        expect(response.body).not_to include(I18n.t("unsubscribed.private_topic_description"))
      end
    end
  end

  describe "#unsubscribed" do
    it "raises not found on invalid key" do
      get "/email/unsubscribed", params: { key: "somerandomstring" }
      expect(response.status).to eq(404)
    end

    it "shows the topic of the unsubscribe key, and not another topic" do
      other_topic = Fabricate(:topic)

      post "/email/unsubscribe/#{topic_key}", params: { unwatch_topic: "1" }
      key = Rack::Utils.parse_query(URI(response.location).query)["key"]
      get "/email/unsubscribed", params: { key:, topic_id: other_topic.id }

      expect(response.body).to include(topic.title)
      expect(response.body).not_to include(other_topic.title)
    end

    it "shows the confirmation when the cache entry holds only an email" do
      Discourse.cache.write("key", user.email)

      get "/email/unsubscribed", params: { key: "key" }

      expect(response.body).to include(user.email)
    end

    it "does not expose a private topic" do
      private_topic = Fabricate(:private_message_topic)
      Discourse.cache.write("key", { email: user.email, topic_id: private_topic.id })

      get "/email/unsubscribed", params: { key: "key" }

      expect(response.body).to include(I18n.t("unsubscribed.private_topic_description"))
      expect(response.body).not_to include(private_topic.title)
    end
  end

  describe "#unsubscribe" do
    def checkboxes
      response
        .parsed_body
        .css("input[type=checkbox]")
        .to_h { |checkbox| [checkbox["name"], checkbox.has_attribute?("checked")] }
    end

    it "displays not found if key is not found" do
      get "/email/unsubscribe/#{SecureRandom.hex}"

      expect(response.body).to include(CGI.escapeHTML(I18n.t("unsubscribe.not_found_description")))
    end

    it "displays an error when the key has no associated user" do
      key = digest_key
      user.destroy!

      get "/email/unsubscribe/#{key}"

      expect(response.body).to include(
        CGI.escapeHTML(I18n.t("unsubscribe.user_not_found_description")),
      )
    end

    it "displays log out button if wrong user logged in" do
      user.update!(name: nil)
      sign_in(Fabricate(:admin))

      get "/email/unsubscribe/#{digest_key}"

      expect(response.body).to include(I18n.t("unsubscribe.log_out"))
      expect(response.body).to include(I18n.t("unsubscribe.different_user_description"))
    end

    it "still offers to stop all emails when the plugin that created the key is disabled" do
      get "/email/unsubscribe/#{UnsubscribeKey.create_key_for(user, "disabled_plugin")}"

      expect(checkboxes).to eq("unsubscribe_all" => false)
    end

    it "offers to stop digests, already ticked, or all emails" do
      get "/email/unsubscribe/#{digest_key}"

      expect(checkboxes).to eq("unsubscribe_type" => true, "unsubscribe_all" => false)
      expect(response.body).to include(I18n.t("unsubscribe.types.digest"))
      expect(response.parsed_body.at_css("a[href='/my/preferences/emails']")).to be_present
    end

    it "doesn't offer to stop all emails when they already are" do
      user.user_option.unsubscribe_from_all!

      get "/email/unsubscribe/#{digest_key}"

      expect(checkboxes).to eq("unsubscribe_type" => true)
    end

    it "doesn't offer to turn off mailing list mode when the site has disabled it" do
      enable_mailing_list_mode
      SiteSetting.disable_mailing_list_mode = true

      get "/email/unsubscribe/#{digest_key}"

      expect(checkboxes).not_to have_key("disable_mailing_list")
    end

    it "offers to stop watching the topic and its category" do
      Fabricate(:topic_user_watching, user:, topic:)
      watch_category(:watching_first_post)

      get "/email/unsubscribe/#{topic_key}"

      expect(checkboxes).to eq(
        "unwatch_topic" => true,
        "unwatch_category" => false,
        "unsubscribe_all" => false,
      )
      expect(
        response.parsed_body.css("a.badge-category__wrapper[href='#{topic.category.url}']").size,
      ).to eq(1)
    end

    it "offers to stop watching the topic's tags, but doesn't name hidden ones" do
      tags = [Fabricate(:tag, name: "release"), Fabricate(:tag, name: "bug")]
      hidden_tag = Fabricate(:tag, name: "secret")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      unwatched_tag = Fabricate(:tag, name: "unwatched")
      topic.tags = [*tags, hidden_tag, unwatched_tag]
      [*tags, hidden_tag].each do |tag|
        TagUser.change(user.id, tag.id, TagUser.notification_levels[:watching_first_post])
      end

      get "/email/unsubscribe/#{topic_key}"

      expect(checkboxes).to include("unwatch_tags" => false)
      expect(response.body).to include("Stop watching these tags: bug, release<")
    end

    it "offers to mute a watched topic in mailing list mode, as unwatching wouldn't stop it" do
      enable_mailing_list_mode
      Fabricate(:topic_user_watching, user:, topic:)

      get "/email/unsubscribe/#{topic_key}"

      expect(checkboxes).to eq(
        "mute_topic" => true,
        "disable_mailing_list" => false,
        "unsubscribe_all" => false,
      )
    end

    it "calls a personal message a message, and offers to unwatch it even in mailing list mode" do
      enable_mailing_list_mode
      pm_post = Fabricate(:private_message_post, recipient: user)
      key = UnsubscribeKey.create_key_for(user, UnsubscribeKey::TOPIC_TYPE, post: pm_post)

      get "/email/unsubscribe/#{key}"

      expect(response.body).to include("Mute this message")

      Fabricate(:topic_user_watching, user:, topic: pm_post.topic)

      get "/email/unsubscribe/#{key}"

      expect(response.body).to include("Stop watching this message")
      expect(checkboxes).to include("unwatch_topic" => true, "disable_mailing_list" => false)
    end

    it "hides topic details after the key owner loses access" do
      key = topic_key
      category = Fabricate(:private_category, group: Fabricate(:group))
      topic.change_category_to_id(category.id)
      topic.update!(title: "Renamed restricted topic")
      watch_category

      get "/email/unsubscribe/#{key}"

      expect(checkboxes).to eq("unsubscribe_all" => false)
      expect(response.body).not_to include(topic.title)
      expect(response.body).not_to include(category.name)
    end
  end
end
