# frozen_string_literal: true

RSpec.describe LocalizedCookedPostProcessor do
  fab!(:post)
  fab!(:upload1, :upload)
  fab!(:upload2, :upload)

  let(:image_url) { upload1.short_url }
  let(:image_url_2) { upload2.short_url }

  let(:raw_with_uploads) { <<~RAW }
    これは翻訳されたコンテンツです。
    ![image](#{image_url})
    ![image2](#{image_url_2})
    RAW

  let(:cooked_with_uploads) { PrettyText.cook(raw_with_uploads) }

  let(:localization) do
    Fabricate(:post_localization, post: post, raw: raw_with_uploads, cooked: cooked_with_uploads)
  end

  let(:processor) { LocalizedCookedPostProcessor.new(localization, post) }

  describe "#post_process" do
    it "calls link_post_uploads on the localization" do
      localization.expects(:link_post_uploads).with(
        fragments: processor.instance_variable_get(:@doc),
      )
      processor.post_process
    end

    it "triggers the localized cooked post-process event", :aggregate_failures do
      events =
        DiscourseEvent.track_events(:post_process_localized_cooked) { processor.post_process }

      expect(events.size).to eq(1)
      expect(events.first[:params].first.to_html).to include(upload1.base62_sha1)
      expect(events.first[:params].second).to eq(post)
      expect(events.first[:params].third).to eq(localization)
    end

    it "creates upload references for uploads in the localization" do
      processor.post_process

      upload_ids = UploadReference.where(target: localization).pluck(:upload_id)
      expect(upload_ids).to contain_exactly(upload1.id, upload2.id)
    end

    it "uses PostLocalization as the target type for upload references" do
      processor.post_process

      upload_ref = UploadReference.find_by(target: localization, upload_id: upload1.id)
      expect(upload_ref.target_type).to eq("PostLocalization")
      expect(upload_ref.target_id).to eq(localization.id)
    end

    context "when the localization already has upload references" do
      before do
        UploadReference.create!(
          target: localization,
          upload: upload1,
          created_at: Time.zone.now,
          updated_at: Time.zone.now,
        )
      end

      it "removes stale references while preserving surviving ones" do
        surviving_ref_id = localization.upload_references.first.id
        stale_upload = Fabricate(:upload)
        stale_ref = UploadReference.create!(target: localization, upload: stale_upload)

        processor.post_process

        expect(UploadReference.exists?(surviving_ref_id)).to eq(true)
        expect(UploadReference.exists?(stale_ref.id)).to eq(false)
        expect(localization.reload.upload_references.pluck(:upload_id)).to contain_exactly(
          upload1.id,
          upload2.id,
        )
      end
    end

    it "uses the persisted rendering user for localized oneboxes" do
      author = Fabricate(:admin, refresh_auto_groups: true)
      rendering_user = Fabricate(:user)
      onebox_url = "https://example.com/localized-rendering-principal"

      localized_post = Fabricate(:post, user: author, raw: onebox_url)
      localized_post.rendering_user_id = rendering_user.id
      localized_post.save!

      onebox_localization =
        Fabricate(
          :post_localization,
          post: localized_post,
          locale: "ja",
          raw: onebox_url,
          cooked: PrettyText.cook(onebox_url),
        )

      expect(localized_post.reload.last_editor_id).to eq(author.id)
      expect(localized_post.rendering_user_id).to eq(rendering_user.id)

      Oneboxer
        .expects(:onebox)
        .with(
          onebox_url,
          invalidate_oneboxes: false,
          user_id: rendering_user.id,
          category_id: localized_post.topic.category_id,
          locale: "ja",
        )
        .returns(nil)

      described_class.new(onebox_localization, localized_post).post_process_oneboxes
    end

    context "with an internal topic onebox" do
      fab!(:linked_topic) { Fabricate(:topic, title: "Sun Tzu's strategies", locale: "en") }
      fab!(:linked_post) do
        Fabricate(
          :post,
          topic: linked_topic,
          post_number: 1,
          locale: "en",
          raw: "Subdue the enemy without fighting.",
        )
      end

      let(:onebox_localization) do
        raw = linked_topic.url
        Fabricate(
          :post_localization,
          post: post,
          locale: "ja",
          raw: raw,
          cooked: PrettyText.cook(raw),
        )
      end

      before do
        SiteSetting.content_localization_enabled = true
        Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
        Fabricate(:post_localization, post: linked_post, locale: "ja", cooked: "<p>戦わずして勝つ</p>")
      end

      it "renders the onebox card in the localization's locale" do
        processor = LocalizedCookedPostProcessor.new(onebox_localization, post)
        processor.post_process_oneboxes

        html = processor.html
        expect(html).to include("孫子の兵法")
        expect(html).to include("戦わずして勝つ")
        expect(html).not_to include("Sun Tzu")
        expect(html).not_to include("Subdue the enemy")
      end
    end

    it "keeps a link resolving to media when the localizer can't embed media" do
      url = "https://image.com/picture"
      Oneboxer
        .stubs(:onebox)
        .with(url, anything)
        .returns(Onebox::Engine::ImageOnebox.new(url).to_html)
      SiteSetting.embedded_media_post_allowed_groups = Fabricate(:group, users: [post.user]).id.to_s
      localizer = Fabricate(:user, refresh_auto_groups: true)
      media_localization =
        Fabricate(
          :post_localization,
          post:,
          raw: url,
          cooked: PrettyText.cook(url),
          localizer_user_id: localizer.id,
        )

      processor = LocalizedCookedPostProcessor.new(media_localization, post)
      stub_image_size(width: 100, height: 200)
      processor.post_process_oneboxes

      expect(Nokogiri::HTML5.fragment(processor.html).css("img")).to be_empty
    end

    context "when secure uploads is enabled" do
      before do
        setup_s3
        SiteSetting.authorized_extensions = "pdf|png|jpg|csv"
        SiteSetting.secure_uploads = true
      end

      it "sets access_control_post_id to the parent post" do
        processor.post_process

        upload1.reload
        expect(upload1.access_control_post_id).to eq(post.id)
      end

      it "does not override existing access_control_post_id" do
        other_post = Fabricate(:post)
        upload1.update!(access_control_post_id: other_post.id)

        processor.post_process

        upload1.reload
        expect(upload1.access_control_post_id).to eq(other_post.id)
      end
    end
  end
end
