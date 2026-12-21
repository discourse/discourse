# frozen_string_literal: true

RSpec.describe "Poll hashtag destination audience visibility" do
  fab!(:admin)
  fab!(:member) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
  fab!(:public_category, :category)
  fab!(:restricted_group, :group)
  fab!(:restricted_category) do
    Fabricate(
      :private_category,
      group: restricted_group,
      name: "Confidential Plans",
      slug: "confidential-plans",
    )
  end

  before do
    SiteSetting.poll_enabled = true
    SiteSetting.tagging_enabled = true
  end

  it "keeps restricted category hashtags raw in poll titles and options on public wikis and preserves votes across edits" do
    post = create_post(user: admin, category: public_category, raw: <<~MD)
          Intro text.

          [poll type=regular results=always]
          # Vote on ##{restricted_category.slug}
          * Option ##{restricted_category.slug}
          * Keep as is
          [/poll]
        MD
    post.update!(wiki: true)
    poll = post.polls.first

    expect(poll.title).not_to include(restricted_category.name)
    expect(poll.title).to include("hashtag-raw")
    expect(poll.poll_options.first.html).not_to include(restricted_category.name)

    DiscoursePoll::Poll.vote(member, post.id, poll.name, [poll.poll_options.first.digest])

    sign_in(member)
    freeze_time (SiteSetting.poll_edit_window_mins + 2).minutes.from_now
    put "/posts/#{post.id}.json", params: { post: { raw: <<~MD } }
      Edited intro text.

      [poll type=regular results=always]
      # Vote on ##{restricted_category.slug}
      * Option ##{restricted_category.slug}
      * Keep as is
      [/poll]
    MD

    expect(response.status).to eq(200)
    expect(poll.reload.poll_votes.count).to eq(1)
    expect(poll.title).not_to include(restricted_category.name)
  end

  it "resolves restricted category hashtags in polls inside topics of that restricted category" do
    post = create_post(user: admin, category: restricted_category, raw: <<~MD)
          [poll type=regular results=always]
          # Vote on ##{restricted_category.slug}
          * Option ##{restricted_category.slug}
          * Defer
          [/poll]
        MD
    poll = post.polls.first

    expect(poll.title).to include(restricted_category.name)
    expect(poll.poll_options.first.html).to include(restricted_category.name)
  end
end
