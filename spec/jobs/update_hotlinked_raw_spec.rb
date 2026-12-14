# frozen_string_literal: true

RSpec.describe Jobs::UpdateHotlinkedRaw do
  fab!(:rendering_user, :user)
  fab!(:image_upload)

  it "preserves the rendering user while mechanically replacing a hotlinked image" do
    origin = "http://foo.bar/#{image_upload.original_filename}"
    post = Fabricate(:post, raw: "look at this:\n#{origin}")

    post.rendering_user_id = rendering_user.id
    post.save!

    PostHotlinkedMedia.create!(
      post:,
      upload: image_upload,
      url: PostHotlinkedMedia.normalize_src(origin),
      status: :downloaded,
    )

    described_class.new.execute(post_id: post.id)

    post.reload

    expect(post.raw).not_to include(origin)
    expect(post.raw).to include(image_upload.short_url)
    expect(post.last_editor_id).to eq(Discourse::SYSTEM_USER_ID)
    expect(post.rendering_user_id).to eq(rendering_user.id)
  end

  context "with a submitted form" do
    fab!(:upload)
    let(:url) { "https://x.co/i.png" }
    let(:template) do
      Fabricate(
        :form_template,
        template: [
          { id: "image", type: "composer" },
          { id: "source", type: "input", validations: { type: "url" } },
        ].as_json.to_yaml,
        output_template: "An invitation: {{ answers.image }}",
      )
    end
    let(:submission) do
      FormTemplate::Submission.from_template(
        template,
        answers: {
          "image" => "![game](#{url})",
          "source" => url,
        },
      )
    end
    let(:post) do
      post = create_post(raw: submission.render, form_data: submission.to_h)
      post.post_hotlinked_media.create!(
        url: PostHotlinkedMedia.normalize_src(url),
        upload:,
        status: :downloaded,
      )
      post
    end

    it "keeps a submitted form editable after replacing hotlinked images in its answers" do
      described_class.new.execute(post_id: post.id)

      post.reload
      expect(post.raw).to include(upload.short_url)
      expect(post.raw).not_to include(url)
      expect(post.form_submission.answers["image"]).to include(upload.short_url)
      expect(post.form_submission.answers["source"]).to eq(url)
    end

    it "falls back to markdown editing when the rewritten answers outgrow the size cap" do
      stub_const(
        FormTemplate::RenderSubmission,
        :MAX_PAYLOAD_SIZE,
        JSON.generate(post.form_data["answers"]).bytesize + 1,
      ) { described_class.new.execute(post_id: post.id) }

      post.reload
      expect(post.raw).to include(upload.short_url)
      expect(post.form_data).to eq(submission.to_h)
      expect(post.form_submission).to be_nil
    end
  end
end
