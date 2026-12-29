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
end
