# frozen_string_literal: true

describe PostLocalizationsController do
  fab!(:user)
  fab!(:group)
  fab!(:post_record) { Fabricate(:post, version: 100) }

  let(:locale) { "ja" }
  let(:raw) { "これは翻訳です。" }

  before do
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "ja"
    SiteSetting.content_localization_allowed_groups = group.id.to_s
    group.add(user)
    sign_in(user)
  end

  shared_examples "a route that hides inaccessible posts" do
    before { SiteSetting.detailed_404 = false }

    it "returns the same not found response for inaccessible and nonexistent posts" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_post = Fabricate(:post, topic: Fabricate(:topic, category: private_category))
      private_message_post = Fabricate(:private_message_post)
      nonexistent_post_id = Post.maximum(:id) + 10_000

      Fabricate(:post_localization, post: private_post, locale:)
      Fabricate(:post_localization, post: private_message_post, locale:)

      make_request.call(nonexistent_post_id)

      expect(response.status).to eq(404)
      nonexistent_post_response = response.parsed_body

      [private_post, private_message_post].each do |inaccessible_post|
        expect { make_request.call(inaccessible_post.id) }.not_to change {
          [PostLocalization.count, inaccessible_post.reload.locale]
        }

        expect(response.status).to eq(404)
        expect(response.parsed_body).to eq(nonexistent_post_response)
      end
    end

    it "hides inaccessible posts even when localization is disabled" do
      SiteSetting.content_localization_enabled = false
      private_post =
        Fabricate(
          :post,
          topic:
            Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group))),
        )

      make_request.call(private_post.id)

      expect(response.status).to eq(404)
    end

    it "keeps the forbidden response for inaccessible posts when detailed_404 is enabled" do
      SiteSetting.detailed_404 = true
      private_post =
        Fabricate(
          :post,
          topic:
            Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group))),
        )

      make_request.call(private_post.id)

      expect(response.status).to eq(403)
    end
  end

  describe "#show" do
    it "allows users in allowed groups to view localizations" do
      Fabricate(:post_localization, post: post_record, locale:)

      get "/post_localizations/#{post_record.id}.json"

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["post_localizations"].length).to eq(1)
    end

    it "denies users not in allowed groups" do
      group.remove(user)

      get "/post_localizations/#{post_record.id}.json"

      expect(response.status).to eq(403)
    end

    it_behaves_like "a route that hides inaccessible posts" do
      let(:make_request) { ->(post_id) { get "/post_localizations/#{post_id}.json" } }
    end

    context "with author localization enabled" do
      fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:author_post) { Fabricate(:post, user: author) }

      before do
        SiteSetting.content_localization_allow_author_localization = true
        group.remove(author)
      end

      it "allows post authors to view localizations for their own posts" do
        Fabricate(:post_localization, post: author_post, locale:)
        sign_in(author)

        get "/post_localizations/#{author_post.id}.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["post_localizations"].length).to eq(1)
      end

      it "denies post authors from viewing localizations for others' posts" do
        Fabricate(:post_localization, post: post_record, locale:)
        sign_in(author)

        get "/post_localizations/#{post_record.id}.json"

        expect(response.status).to eq(403)
      end
    end
  end

  describe "#create_or_update" do
    context "when localization does not exist" do
      it "creates a new localization" do
        expect {
          post "/post_localizations/create_or_update.json",
               params: {
                 post_id: post_record.id,
                 locale:,
                 raw:,
               }
        }.to change { PostLocalization.count }.by(1)

        expect(response.status).to eq(201)
        localization = PostLocalization.last
        expect(localization).to have_attributes(
          locale:,
          raw:,
          post_id: post_record.id,
          post_version: post_record.version,
          localizer_user_id: user.id,
        )
      end
    end

    context "when localization already exists" do
      it "updates the existing localization" do
        localization = Fabricate(:post_localization, post: post_record, locale:, raw: "古い翻訳")
        new_user = Fabricate(:user, groups: [group])
        sign_in(new_user)

        expect {
          post "/post_localizations/create_or_update.json",
               params: {
                 post_id: post_record.id,
                 locale:,
                 raw:,
               }
        }.not_to change { PostLocalization.count }

        expect(response.status).to eq(200)
        localization.reload
        expect(localization.raw).to eq(raw)
        expect(localization.localizer_user_id).to eq(new_user.id)
      end
    end

    it "returns forbidden if user is not in allowed group" do
      group.remove(user)

      post "/post_localizations/create_or_update.json",
           params: {
             post_id: post_record.id,
             locale:,
             raw:,
           }

      expect(response.status).to eq(403)
    end

    it "returns not found if post does not exist" do
      post "/post_localizations/create_or_update.json", params: { post_id: -1, locale:, raw: }

      expect(response.status).to eq(404)
    end

    it_behaves_like "a route that hides inaccessible posts" do
      let(:make_request) do
        ->(post_id) do
          post "/post_localizations/create_or_update.json", params: { post_id:, locale:, raw: }
        end
      end
    end

    context "with author localization" do
      fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:author_post) { Fabricate(:post, user: author, version: 100) }
      fab!(:other_user, :user)

      before { group.remove(author) }

      context "for post authors" do
        it "allows post author to create localization on their own post" do
          sign_in(author)

          SiteSetting.content_localization_allow_author_localization = false
          expect {
            post "/post_localizations/create_or_update.json",
                 params: {
                   post_id: author_post.id,
                   locale:,
                   raw:,
                 }
          }.not_to change { PostLocalization.count }

          SiteSetting.content_localization_allow_author_localization = true
          expect {
            post "/post_localizations/create_or_update.json",
                 params: {
                   post_id: author_post.id,
                   locale:,
                   raw:,
                 }
          }.to change { PostLocalization.count }.by(1)
          expect(response.status).to eq(201)
          localization = PostLocalization.last
          expect(localization.localizer_user_id).to eq(author.id)
        end

        it "denies post author from creating localization on others' posts" do
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          expect {
            post "/post_localizations/create_or_update.json",
                 params: {
                   post_id: post_record.id,
                   locale:,
                   raw:,
                 }
          }.not_to change { PostLocalization.count }

          expect(response.status).to eq(403)
        end

        it "rejects a localized raw longer than the post length limit" do
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)
          oversized_raw = "a" * (SiteSetting.max_post_length + 1)

          expect {
            post "/post_localizations/create_or_update.json",
                 params: {
                   post_id: author_post.id,
                   locale:,
                   raw: oversized_raw,
                 }
          }.not_to change { PostLocalization.count }

          expect(response.status).to eq(400)
          expect(response.parsed_body["errors"].first).to include(
            "Body is limited to 32000 characters; you entered 32001.",
          )
        end

        it "only accepts locales the site localizes into" do
          SiteSetting.content_localization_allow_author_localization = true
          sign_in(author)

          %w[x1 fr].each do |rejected_locale|
            expect {
              post "/post_localizations/create_or_update.json",
                   params: {
                     post_id: author_post.id,
                     locale: rejected_locale,
                     raw: "Translated body",
                   }
            }.not_to change { PostLocalization.count }

            expect(response.status).to eq(400)
          end

          expect {
            post "/post_localizations/create_or_update.json",
                 params: {
                   post_id: author_post.id,
                   locale: SiteSetting.default_locale,
                   raw: "Translated body",
                 }
          }.to change { PostLocalization.count }.by(1)
          expect(response.status).to eq(201)
        end

        it "allows author to update their own localization" do
          localization =
            Fabricate(
              :post_localization,
              post: author_post,
              locale:,
              raw: "古い翻訳",
              localizer_user_id: author.id,
            )
          sign_in(author)

          SiteSetting.content_localization_allow_author_localization = false
          expect {
            post "/post_localizations/create_or_update.json",
                 params: {
                   post_id: author_post.id,
                   locale:,
                   raw:,
                 }
          }.not_to change { localization.reload.raw }

          SiteSetting.content_localization_allow_author_localization = true
          post "/post_localizations/create_or_update.json",
               params: {
                 post_id: author_post.id,
                 locale:,
                 raw:,
               }
          expect(response.status).to eq(200)
          localization.reload
          expect(localization.raw).to eq(raw)
        end
      end

      it "allows users in allowed groups full access regardless of author setting" do
        localization =
          Fabricate(:post_localization, post: author_post, locale:, localizer_user_id: author.id)
        sign_in(user)

        SiteSetting.content_localization_allow_author_localization = false
        expect {
          post "/post_localizations/create_or_update.json",
               params: {
                 post_id: author_post.id,
                 locale:,
                 raw: "1",
               }
        }.to change { localization.reload.raw }

        SiteSetting.content_localization_allow_author_localization = true
        expect {
          post "/post_localizations/create_or_update.json",
               params: {
                 post_id: author_post.id,
                 locale:,
                 raw: "2",
               }
        }.to change { localization.reload.raw }
      end
    end
  end

  describe "#update_locale" do
    it "updates the original post locale without changing the topic locale" do
      post_record.topic.update!(locale: "fr")
      original_version = post_record.version

      put "/post_localizations/#{post_record.id}/locale.json", params: { locale: "de" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["locale"]).to eq("de")
      expect(post_record.reload.locale).to eq("de")
      expect(post_record.version).to eq(original_version)
      expect(post_record.topic.reload.locale).to eq("fr")
    end

    it "destroys localizations in the post's new language" do
      Fabricate(:post_localization, post: post_record, locale: "ja")
      es_localization = Fabricate(:post_localization, post: post_record, locale: "es")

      put "/post_localizations/#{post_record.id}/locale.json", params: { locale: "ja" }

      expect(response.status).to eq(200)
      expect(post_record.localizations.reload).to contain_exactly(es_localization)
    end

    it "returns forbidden when the user cannot localize the post" do
      group.remove(user)

      expect {
        put "/post_localizations/#{post_record.id}/locale.json", params: { locale: "ja" }
      }.not_to change { post_record.reload.locale }

      expect(response.status).to eq(403)
    end

    it "rejects values that are not a single known locale" do
      post_record.update!(locale: "en")

      %w[not_a_locale en|ja].each do |invalid_locale|
        expect {
          put "/post_localizations/#{post_record.id}/locale.json",
              params: {
                locale: invalid_locale,
              }
        }.not_to change { post_record.reload.locale }

        expect(response.status).to eq(400)
      end
    end

    it "allows the original post locale to be cleared" do
      post_record.update!(locale: "en")

      put "/post_localizations/#{post_record.id}/locale.json", params: { locale: "" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["locale"]).to be_nil
      expect(post_record.reload.locale).to be_nil
    end

    it_behaves_like "a route that hides inaccessible posts" do
      let(:make_request) do
        ->(post_id) { put "/post_localizations/#{post_id}/locale.json", params: { locale: "de" } }
      end
    end
  end

  describe "#destroy" do
    it "destroys the localization" do
      Fabricate(:post_localization, post: post_record, locale:)

      expect {
        delete "/post_localizations/destroy.json", params: { post_id: post_record.id, locale: }
      }.to change { PostLocalization.count }.by(-1)

      expect(response.status).to eq(204)
    end

    it "returns 404 if localization is missing" do
      delete "/post_localizations/destroy.json", params: { post_id: post_record.id, locale: "nope" }

      expect(response.status).to eq(404)
    end

    it_behaves_like "a route that hides inaccessible posts" do
      let(:make_request) do
        ->(post_id) { delete "/post_localizations/destroy.json", params: { post_id:, locale: } }
      end
    end

    context "with author localization" do
      fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:author_post) { Fabricate(:post, user: author, version: 100) }
      fab!(:other_user, :user)

      before { group.remove(author) }

      context "for post authors" do
        it "allows author to delete their own localization" do
          Fabricate(:post_localization, post: author_post, locale:, localizer_user_id: author.id)
          sign_in(author)

          SiteSetting.content_localization_allow_author_localization = false
          expect {
            delete "/post_localizations/destroy.json", params: { post_id: author_post.id, locale: }
          }.not_to change { PostLocalization.count }

          SiteSetting.content_localization_allow_author_localization = true
          expect {
            delete "/post_localizations/destroy.json", params: { post_id: author_post.id, locale: }
          }.to change { PostLocalization.count }.by(-1)

          expect(response.status).to eq(204)
        end
      end
    end
  end
end
