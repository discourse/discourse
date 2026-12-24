# frozen_string_literal: true

describe TopicLocalizationsController do
  fab!(:user)
  fab!(:group)
  fab!(:topic)

  let(:locale) { "ja" }
  let(:title) { "これはトピックの翻訳です。" }

  before do
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "ja"
    SiteSetting.content_localization_allowed_groups = group.id.to_s
    group.add(user)
    sign_in(user)
  end

  shared_examples "a route that hides inaccessible topics" do
    before { SiteSetting.detailed_404 = false }

    it "returns the same not found response for inaccessible and nonexistent topics" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic, category: private_category)
      private_message = Fabricate(:private_message_topic)
      nonexistent_topic_id = Topic.maximum(:id) + 10_000

      Fabricate(:topic_localization, topic: private_topic, locale:)
      Fabricate(:topic_localization, topic: private_message, locale:)

      make_request.call(nonexistent_topic_id)

      expect(response.status).to eq(404)
      nonexistent_topic_response = response.parsed_body

      [private_topic, private_message].each do |inaccessible_topic|
        expect { make_request.call(inaccessible_topic.id) }.not_to change {
          [TopicLocalization.count, inaccessible_topic.reload.locale]
        }

        expect(response.status).to eq(404)
        expect(response.parsed_body).to eq(nonexistent_topic_response)
      end
    end

    it "hides inaccessible topics even when localization is disabled" do
      SiteSetting.content_localization_enabled = false
      private_topic =
        Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))

      make_request.call(private_topic.id)

      expect(response.status).to eq(404)
    end

    it "keeps the forbidden response for inaccessible topics when detailed_404 is enabled" do
      SiteSetting.detailed_404 = true
      private_topic =
        Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
      Fabricate(:topic_localization, topic: private_topic, locale:)

      make_request.call(private_topic.id)

      expect(response.status).to eq(403)
    end
  end

  describe "#show" do
    fab!(:topic_localization) { Fabricate(:topic_localization, topic:, locale: "ja") }

    it "returns the localization" do
      get "/topic_localizations/#{topic.id}/ja.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["title"]).to eq(topic_localization.title)
      expect(response.parsed_body["locale"]).to eq("ja")
    end

    it "returns 404 for non-existent localization" do
      get "/topic_localizations/#{topic.id}/fr.json"
      expect(response.status).to eq(404)
    end

    it "returns 404 for non-existent topic" do
      get "/topic_localizations/-1/ja.json"
      expect(response.status).to eq(404)
    end

    it_behaves_like "a route that hides inaccessible topics" do
      let(:make_request) { ->(topic_id) { get "/topic_localizations/#{topic_id}/#{locale}.json" } }
    end
  end

  describe "#create_or_update" do
    context "when localization does not exist" do
      it "creates a new localization" do
        expect {
          post "/topic_localizations/create_or_update.json",
               params: {
                 topic_id: topic.id,
                 locale:,
                 title:,
               }
        }.to change { TopicLocalization.count }.by(1)
        expect(response.status).to eq(201)
        expect(TopicLocalization.last).to have_attributes(
          locale:,
          title:,
          topic_id: topic.id,
          localizer_user_id: user.id,
        )
      end
    end

    context "when localization already exists" do
      it "updates the existing localization" do
        topic_localization =
          Fabricate(:topic_localization, topic: topic, locale: locale, title: "Old title")
        new_user = Fabricate(:user, groups: [group])
        sign_in(new_user)

        expect {
          post "/topic_localizations/create_or_update.json",
               params: {
                 topic_id: topic.id,
                 locale: locale,
                 title: title,
               }
        }.not_to change { TopicLocalization.count }

        expect(response.status).to eq(200)
        topic_localization.reload
        expect(topic_localization).to have_attributes(
          locale: locale,
          title: title,
          localizer_user_id: new_user.id,
        )
      end
    end

    it "returns forbidden if user not in allowed group" do
      group.remove(user)
      expect {
        post "/topic_localizations/create_or_update.json",
             params: {
               topic_id: topic.id,
               locale:,
               title:,
             }
      }.not_to change { TopicLocalization.count }
      expect(response.status).to eq(403)
    end

    it_behaves_like "a route that hides inaccessible topics" do
      let(:make_request) do
        ->(topic_id) do
          post "/topic_localizations/create_or_update.json", params: { topic_id:, locale:, title: }
        end
      end
    end

    context "with author localization" do
      fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:author_topic) { Fabricate(:topic, user: author) }
      fab!(:other_user, :user)

      before { group.remove(author) }

      context "for topic authors" do
        it "allows topic author to create localization on their own topic" do
          sign_in(author)

          SiteSetting.content_localization_allow_author_localization = false
          expect {
            post "/topic_localizations/create_or_update.json",
                 params: {
                   topic_id: author_topic.id,
                   locale:,
                   title:,
                 }
          }.not_to change { TopicLocalization.count }

          SiteSetting.content_localization_allow_author_localization = true
          expect {
            post "/topic_localizations/create_or_update.json",
                 params: {
                   topic_id: author_topic.id,
                   locale:,
                   title:,
                 }
          }.to change { TopicLocalization.count }.by(1)
          expect(response.status).to eq(201)
          localization = TopicLocalization.last
          expect(localization.localizer_user_id).to eq(author.id)
        end

        it "denies topic author from creating localization on others' topics" do
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          expect {
            post "/topic_localizations/create_or_update.json",
                 params: {
                   topic_id: topic.id,
                   locale:,
                   title:,
                 }
          }.not_to change { TopicLocalization.count }
          expect(response.status).to eq(403)
        end

        it "rejects an oversized localized title and never serves it to readers" do
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          put "/topic_localizations/#{author_topic.id}/locale.json", params: { locale: "ja" }
          expect(response.status).to eq(200)

          oversized_title = "a" * (SiteSetting.max_topic_title_length + 1)

          expect {
            post "/topic_localizations/create_or_update.json",
                 params: {
                   topic_id: author_topic.id,
                   locale: SiteSetting.default_locale,
                   title: oversized_title,
                 }
          }.not_to change { TopicLocalization.count }

          expect(response.status).to eq(400)
          expect(response.parsed_body["errors"].first).to include("Title is too long")

          sign_out
          get "/latest"

          expect(response.status).to eq(200)
          expect(response.body).not_to include(oversized_title)
        end

        it "only accepts locales the site localizes into" do
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          %w[x1 fr].each do |rejected_locale|
            expect {
              post "/topic_localizations/create_or_update.json",
                   params: {
                     topic_id: author_topic.id,
                     locale: rejected_locale,
                     title: "Translated title",
                   }
            }.not_to change { TopicLocalization.count }

            expect(response.status).to eq(400)
          end

          expect {
            post "/topic_localizations/create_or_update.json",
                 params: {
                   topic_id: author_topic.id,
                   locale: SiteSetting.default_locale,
                   title: "Translated title",
                 }
          }.to change { TopicLocalization.count }.by(1)
          expect(response.status).to eq(201)
        end
      end

      describe "updates for topic authors" do
        it "allows topic author to update localization on their own topic" do
          Fabricate(:topic_localization, topic: author_topic, locale:, title: "Old title")
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          expect {
            post "/topic_localizations/create_or_update.json",
                 params: {
                   topic_id: author_topic.id,
                   locale:,
                   title:,
                 }
          }.not_to change { TopicLocalization.count }
          expect(response.status).to eq(200)
          localization = TopicLocalization.find_by(topic: author_topic, locale:)
          expect(localization.title).to eq(title)
          expect(localization.localizer_user_id).to eq(author.id)
        end

        it "denies topic author from updating localization on others' topics" do
          Fabricate(:topic_localization, topic: topic, locale:, title: "Old title")
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          expect {
            post "/topic_localizations/create_or_update.json",
                 params: {
                   topic_id: topic.id,
                   locale:,
                   title:,
                 }
          }.not_to change { TopicLocalization.count }
          expect(response.status).to eq(403)
        end
      end
    end
  end

  describe "#update_locale" do
    it "updates the original topic title locale without changing the first post locale" do
      first_post = Fabricate(:post, topic:, locale: "fr")

      put "/topic_localizations/#{topic.id}/locale.json", params: { locale: "de" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["locale"]).to eq("de")
      expect(topic.reload.locale).to eq("de")
      expect(first_post.reload.locale).to eq("fr")
    end

    it "destroys localizations in the topic's new language" do
      Fabricate(:topic_localization, topic:, locale: "ja")
      es_localization = Fabricate(:topic_localization, topic:, locale: "es")

      put "/topic_localizations/#{topic.id}/locale.json", params: { locale: "ja" }

      expect(response.status).to eq(200)
      expect(topic.localizations.reload).to contain_exactly(es_localization)
    end

    it "returns forbidden when the user cannot localize the topic" do
      group.remove(user)

      expect {
        put "/topic_localizations/#{topic.id}/locale.json", params: { locale: "ja" }
      }.not_to change { topic.reload.locale }

      expect(response.status).to eq(403)
    end

    it "rejects values that are not a single known locale" do
      topic.update!(locale: "en")

      %w[not_a_locale en|ja].each do |invalid_locale|
        expect {
          put "/topic_localizations/#{topic.id}/locale.json", params: { locale: invalid_locale }
        }.not_to change { topic.reload.locale }

        expect(response.status).to eq(400)
      end
    end

    it_behaves_like "a route that hides inaccessible topics" do
      let(:make_request) do
        ->(topic_id) do
          put "/topic_localizations/#{topic_id}/locale.json", params: { locale: "de" }
        end
      end
    end
  end

  describe "#destroy" do
    context "with an existing localization" do
      fab!(:topic_localization) { Fabricate(:topic_localization, topic:, locale: "ja") }

      it "destroys the localization" do
        expect {
          delete "/topic_localizations/destroy.json", params: { topic_id: topic.id, locale: "ja" }
        }.to change { TopicLocalization.count }.by(-1)
        expect(response.status).to eq(204)
      end

      it "returns forbidden if user not allowed" do
        group.remove(user)
        expect {
          delete "/topic_localizations/destroy.json", params: { topic_id: topic.id, locale: "ja" }
        }.not_to change { TopicLocalization.count }
        expect(response.status).to eq(403)
      end

      it "returns not found if localization is missing" do
        expect {
          delete "/topic_localizations/destroy.json", params: { topic_id: -1, locale: "ja" }
        }.not_to change { TopicLocalization.count }
        expect(response.status).to eq(404)
      end

      it_behaves_like "a route that hides inaccessible topics" do
        let(:make_request) do
          ->(topic_id) do
            delete "/topic_localizations/destroy.json", params: { topic_id:, locale: }
          end
        end
      end
    end

    context "with author localization" do
      fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:author_topic) { Fabricate(:topic, user: author) }
      fab!(:other_user, :user)

      before { group.remove(author) }

      context "for topic authors" do
        it "allows topic author to destroy localization on their own topic" do
          Fabricate(:topic_localization, topic: author_topic, locale:, title: "Title")
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          expect {
            delete "/topic_localizations/destroy.json",
                   params: {
                     topic_id: author_topic.id,
                     locale:,
                   }
          }.to change { TopicLocalization.count }.by(-1)
          expect(response.status).to eq(204)
        end

        it "denies topic author from destroying localization on others' topics" do
          Fabricate(:topic_localization, topic: topic, locale:, title: "Title")
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          expect {
            delete "/topic_localizations/destroy.json", params: { topic_id: topic.id, locale: }
          }.not_to change { TopicLocalization.count }
          expect(response.status).to eq(403)
        end
      end
    end
  end
end
