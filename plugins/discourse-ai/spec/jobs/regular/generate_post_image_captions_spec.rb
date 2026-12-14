# frozen_string_literal: true

describe Jobs::GeneratePostImageCaptions do
  fab!(:upload) do
    UploadCreator.new(
      file_from_fixtures(
        "100x100.jpg",
        "images",
        Rails.root.join("plugins/discourse-ai/spec/fixtures").to_s,
      ),
      "caption-image.jpg",
    ).create_for(Discourse.system_user.id)
  end
  fab!(:post) { Fabricate(:post, raw: "![searchable image|200x200](#{upload.short_url})") }

  before do
    enable_current_plugin
    llm_model = assign_fake_provider_to(:ai_default_llm_model)
    llm_model.update!(vision_enabled: true)
    SiteSetting.ai_post_image_captions_enabled = true
    SiteSetting.ai_helper_enabled = true
    SearchIndexer.enable
    post.update_column(:cooked, post.cook(post.raw, topic_id: post.topic_id))
    post.link_post_uploads
  end

  after { SearchIndexer.disable }

  it "stores descriptions, reindexes, and queues a rebake", :aggregate_failures do
    description = "A cat beside 字 on a table"

    prompts = nil

    expect_enqueued_with(job: :process_post, args: { post_id: post.id }) do
      DiscourseAi::Completions::Llm.with_prepared_responses([description]) do |_, _, llm_prompts|
        prompts = llm_prompts

        described_class.new.execute(
          post_id: post.id,
          locale: SiteSetting.default_locale,
          base62_sha1s: [upload.base62_sha1],
        )
      end
    end

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)
    prompt = prompts.first

    expect(image_caption.description).to eq(description)
    expect(image_caption).to be_ai
    expect(post.reload.post_search_data.raw_data).to include(description)
    expect(prompt.post_id).to eq(post.id)
    expect(prompt.topic_id).to eq(post.topic_id)
  end

  it "reuses a same-image same-locale description before calling the model", :aggregate_failures do
    existing_post = Fabricate(:post, raw: "![same image|200x200](#{upload.short_url})")
    existing_post.update_column(
      :cooked,
      existing_post.cook(existing_post.raw, topic_id: existing_post.topic_id),
    )
    existing_post.link_post_uploads

    AiPostImageCaption.create!(
      post_id: existing_post.id,
      upload_id: upload.id,
      base62_sha1: upload.base62_sha1,
      locale: SiteSetting.default_locale,
      description: "A reusable description",
      source: :ai,
      attempts: 1,
    )

    DiscourseAi::Completions::Llm.with_prepared_responses(["unused"]) do |canned_response|
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )

      expect(canned_response.completions).to eq(0)
    end

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)

    expect(image_caption.description).to eq("A reusable description")
    expect(image_caption.attempts).to eq(0)
    expect(image_caption).to be_ai
  end

  it "generates a fresh caption instead of copying a manual edit or a legacy caption",
     :aggregate_failures do
    original_post = Fabricate(:post, raw: post.raw)
    original_post.link_post_uploads
    caption =
      AiPostImageCaption.create!(
        post: original_post,
        upload: upload,
        locale: SiteSetting.default_locale,
        base62_sha1: upload.base62_sha1,
        description: "Original AI description",
        source: :ai,
      )
    legacy_caption =
      AiPostImageCaption.create!(
        post: Fabricate(:post),
        upload: upload,
        locale: SiteSetting.default_locale,
        base62_sha1: upload.base62_sha1,
        description: "Legacy caption with no known source",
      )
    override = "A description specific to the original post"
    DiscourseAi::PostImageCaptions.update_caption(
      original_post,
      SiteSetting.default_locale,
      upload.base62_sha1,
      override,
    )

    fresh_description = "A newly generated description for the other post"
    DiscourseAi::Completions::Llm.with_prepared_responses([fresh_description]) do
      described_class.new.execute(post_id: post.id, locale: SiteSetting.default_locale)
    end

    processed = CookedPostProcessor.new(original_post.reload)
    processed.post_process
    image = Nokogiri::HTML5.fragment(processed.html).at_css("img[data-base62-sha1]")

    expect(image["aria-description"]).to eq(override)
    expect(caption.reload).to have_attributes(description: override, source: "manual")
    expect(legacy_caption.reload).to have_attributes(
      description: "Legacy caption with no known source",
      source: "unknown",
    )
    expect(AiPostImageCaption.find_by!(post:, upload:)).to have_attributes(
      description: fresh_description,
      source: "ai",
    )
  end

  it "replaces retryable rows with reused descriptions", :aggregate_failures do
    existing_post = Fabricate(:post, raw: "![same image|200x200](#{upload.short_url})")
    existing_post.update_column(
      :cooked,
      existing_post.cook(existing_post.raw, topic_id: existing_post.topic_id),
    )
    existing_post.link_post_uploads

    AiPostImageCaption.create!(
      post_id: existing_post.id,
      upload_id: upload.id,
      base62_sha1: upload.base62_sha1,
      locale: SiteSetting.default_locale,
      description: "A reusable retry description",
      source: :ai,
      attempts: 1,
    )

    AiPostImageCaption.create!(
      post_id: post.id,
      upload_id: upload.id,
      base62_sha1: upload.base62_sha1,
      locale: SiteSetting.default_locale,
      description: nil,
      attempts: 1,
      last_attempted_at: 2.days.ago,
      last_error: "rate limited",
    )

    DiscourseAi::Completions::Llm.with_prepared_responses(["unused"]) do |canned_response|
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )

      expect(canned_response.completions).to eq(0)
    end

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)

    expect(image_caption.description).to eq("A reusable retry description")
    expect(image_caption).to be_ai
    expect(image_caption.attempts).to eq(0)
    expect(image_caption.last_attempted_at).to be_nil
    expect(image_caption.last_error).to be_nil
  end

  it "keeps a manual edit when an earlier generation finishes", :aggregate_failures do
    captions = AiPostImageCaption.where(post:, upload:, locale: SiteSetting.default_locale)
    override = "A description that belongs only to this post"
    responses =
      Hash.new do |_, _completion_index|
        caption =
          captions.create!(
            base62_sha1: upload.base62_sha1,
            description: "Earlier AI result",
            source: :ai,
          )
        DiscourseAi::PostImageCaptions.update_caption(
          post,
          caption.locale,
          caption.base62_sha1,
          override,
        )
        "Late AI result"
      end

    DiscourseAi::Completions::Llm.with_prepared_responses(responses) do |canned_response|
      described_class.new.execute(post_id: post.id, locale: SiteSetting.default_locale)
      expect(canned_response.completions).to eq(1)
    end

    expect(captions.sole).to have_attributes(description: override, source: "manual", attempts: 0)
  end

  it "ignores images that are no longer in the post" do
    post.update_column(:cooked, "<p>No image</p>")

    DiscourseAi::Completions::Llm.with_prepared_responses(["unused"]) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )
    end

    expect(AiPostImageCaption.exists?(post_id: post.id)).to eq(false)
  end

  it "records uncaptionable backfill candidates" do
    post.update_columns(cooked: "<p>No image</p>", image_upload_id: upload.id)

    described_class.new.execute(post_id: post.id, locale: SiteSetting.default_locale)

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)

    expect(image_caption.description).to be_nil
    expect(image_caption.attempts).to eq(1)
    expect(image_caption.last_error).to eq("no_post_image_nodes")
  end

  it "records a backfill post image that is not captioned in the post", :aggregate_failures do
    AiPostImageCaption.create!(
      post_id: post.id,
      upload_id: upload.id,
      base62_sha1: upload.base62_sha1,
      locale: SiteSetting.default_locale,
      description: "A stored description",
    )
    quoted_upload =
      UploadCreator.new(
        file_from_fixtures(
          "An image of discobot in action.png",
          "images",
          Rails.root.join("plugins/discourse-ai/spec/fixtures").to_s,
        ),
        "quoted-image.png",
      ).create_for(Discourse.system_user.id)
    post.update_column(:image_upload_id, quoted_upload.id)

    described_class.new.execute(post_id: post.id, locale: SiteSetting.default_locale)

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: quoted_upload.id)

    expect(image_caption.description).to be_nil
    expect(image_caption.last_error).to eq("no_post_image_nodes")
    expect(
      DiscourseAi::PostImageCaptions.backfill_targets(limit: 10).map { _1[:post_id] },
    ).not_to include(post.id)
  end

  it "captions an image that was skipped while it was missing from the post", :aggregate_failures do
    AiPostImageCaption.create!(
      post_id: post.id,
      upload_id: upload.id,
      base62_sha1: upload.base62_sha1,
      locale: SiteSetting.default_locale,
      attempts: DiscourseAi::PostImageCaptions::MAX_ATTEMPTS,
      last_attempted_at: Time.zone.now,
      last_error: DiscourseAi::PostImageCaptions::NOT_IN_POST_ERROR,
    )

    DiscourseAi::Completions::Llm.with_prepared_responses(["A now visible image"]) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )
    end

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)

    expect(image_caption).to have_attributes(
      description: "A now visible image",
      attempts: 1,
      last_error: nil,
    )
  end

  it "keeps a localized description when the localization is missing the image",
     :aggregate_failures do
    SiteSetting.content_localization_enabled = true
    localization =
      Fabricate(
        :post_localization,
        post: post,
        locale: "ja",
        raw: "No image",
        cooked: "<p>No image</p>",
      )

    DiscourseAi::Completions::Llm.with_prepared_responses(["日本語の説明"]) do
      described_class.new.execute(post_id: post.id, locale: "ja")
    end

    Jobs::ProcessLocalizedCooked.new.execute(post_localization_id: localization.id, recook: true)

    expect(AiPostImageCaption.find_by(post_id: post.id, locale: "ja").description).to eq("日本語の説明")
    expect(
      DiscourseAi::Completions::Llm.with_prepared_responses(["unused"]) do |_, _, prompts|
        described_class.new.execute(post_id: post.id, locale: "ja")
        prompts
      end,
    ).to be_empty
  end

  it "records blank responses without retrying immediately", :aggregate_failures do
    DiscourseAi::Completions::Llm.with_prepared_responses([""]) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )
    end

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)

    expect(image_caption.description).to be_nil
    expect(image_caption).to be_unknown
    expect(image_caption.attempts).to eq(1)
    expect(image_caption.last_error).to eq("blank_response")

    DiscourseAi::Completions::Llm.with_prepared_responses(["second attempt"]) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )
    end

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)

    expect(image_caption.description).to be_nil
    expect(image_caption.attempts).to eq(1)
  end

  it "updates retryable attempt rows", :aggregate_failures do
    DiscourseAi::Completions::Llm.with_prepared_responses([""]) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )
    end

    AiPostImageCaption.where(
      post_id: post.id,
      locale: SiteSetting.default_locale,
      base62_sha1: upload.base62_sha1,
    ).update_all(last_attempted_at: 2.days.ago)

    DiscourseAi::Completions::Llm.with_prepared_responses(["second attempt"]) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )
    end

    image_caption =
      AiPostImageCaption.find_by(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1: upload.base62_sha1,
      )

    expect(image_caption.description).to eq("second attempt")
    expect(image_caption.attempts).to eq(2)
    expect(image_caption.last_error).to be_nil
  end

  it "limits generated descriptions per post", :aggregate_failures do
    second_upload =
      UploadCreator.new(
        file_from_fixtures(
          "An image of discobot in action.png",
          "images",
          Rails.root.join("plugins/discourse-ai/spec/fixtures").to_s,
        ),
        "second-image.png",
      ).create_for(Discourse.system_user.id)

    SiteSetting.ai_post_image_captions_per_post_limit = 1
    post.update!(
      raw:
        "![first image|200x200](#{upload.short_url})\n\n![second image|200x200](#{second_upload.short_url})",
    )
    post.update_column(:cooked, post.cook(post.raw, topic_id: post.topic_id))
    post.link_post_uploads

    DiscourseAi::Completions::Llm.with_prepared_responses(
      ["first generated description", "unused"],
    ) do |canned_response|
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1, second_upload.base62_sha1],
      )

      expect(canned_response.completions).to eq(1)
    end

    expect(
      AiPostImageCaption.exists?(
        post_id: post.id,
        base62_sha1: upload.base62_sha1,
        description: "first generated description",
      ),
    ).to eq(true)
    expect(
      AiPostImageCaption.exists?(post_id: post.id, base62_sha1: second_upload.base62_sha1),
    ).to eq(false)
  end

  it "stores generated descriptions before a later image fails", :aggregate_failures do
    second_upload =
      UploadCreator.new(
        file_from_fixtures(
          "An image of discobot in action.png",
          "images",
          Rails.root.join("plugins/discourse-ai/spec/fixtures").to_s,
        ),
        "second-image.png",
      ).create_for(Discourse.system_user.id)

    post.update!(
      raw:
        "![first image|200x200](#{upload.short_url})\n\n![second image|200x200](#{second_upload.short_url})",
    )
    post.update_column(:cooked, post.cook(post.raw, topic_id: post.topic_id))
    post.link_post_uploads

    DiscourseAi::Completions::Llm.with_prepared_responses(
      ["A generated first image caption", StandardError.new("rate limited")],
    ) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1, second_upload.base62_sha1],
      )
    end

    expect(AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id).description).to eq(
      "A generated first image caption",
    )
    expect(
      AiPostImageCaption.find_by(post_id: post.id, upload_id: second_upload.id).last_error,
    ).to eq("rate limited")
  end

  it "records non-owned secure uploads without sending them", :aggregate_failures do
    upload.update!(secure: true, access_control_post: Fabricate(:post))

    DiscourseAi::Completions::Llm.with_prepared_responses(["unused"]) do |canned_response|
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )

      expect(canned_response.completions).to eq(0)
    end

    image_caption = AiPostImageCaption.find_by(post_id: post.id, upload_id: upload.id)

    expect(image_caption.description).to be_nil
    expect(image_caption.last_error).to eq("upload_not_captionable")
  end

  it "skips generation when credits are unavailable" do
    LlmCreditAllocation.stubs(:credits_available?).returns(false)

    DiscourseAi::Completions::Llm.with_prepared_responses(["unused"]) do
      described_class.new.execute(
        post_id: post.id,
        locale: SiteSetting.default_locale,
        base62_sha1s: [upload.base62_sha1],
      )
    end

    expect(AiPostImageCaption.exists?(post_id: post.id)).to eq(false)
  end

  it "keeps localized descriptions out of original search data", :aggregate_failures do
    description = "A localized 字 caption"

    DiscourseAi::Completions::Llm.with_prepared_responses([description]) do
      described_class.new.execute(
        post_id: post.id,
        locale: "ja",
        base62_sha1s: [upload.base62_sha1],
      )
    end

    expect(
      AiPostImageCaption.exists?(post_id: post.id, locale: "ja", description: description),
    ).to eq(true)
    expect(post.reload.post_search_data.raw_data).not_to include(description)
  end
end
