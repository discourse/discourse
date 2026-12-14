# frozen_string_literal: true

RSpec.describe Blog::Article::List do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(page:, query:, tag_slug:, author_username:, archive:) }

    let(:page) { nil }
    let(:query) { nil }
    let(:tag_slug) { nil }
    let(:author_username) { nil }
    let(:archive) { nil }

    before { contract.validate }

    context "with a page below the first" do
      let(:page) { "-2" }

      it "starts on the first page" do
        expect(contract.page).to eq(1)
      end
    end

    context "with a padded, over-long query" do
      let(:query) { "  #{"a" * 150}  " }

      it "strips the query and caps its length" do
        expect(contract.query).to eq("a" * Blog::Article::List::MAX_QUERY_LENGTH)
      end
    end

    context "with a query containing LIKE wildcards" do
      let(:query) { "100%_off" }

      it "matches them literally" do
        expect(contract.search_pattern).to eq("%100\\%\\_off%")
      end
    end

    it "puts featured articles first on the unfiltered listing" do
      expect(contract).to be_featured_first
    end

    context "with a query" do
      let(:query) { "needle" }

      it { is_expected.not_to be_featured_first }
    end

    context "with a tag" do
      let(:tag_slug) { "notes" }

      it { is_expected.not_to be_featured_first }
    end

    context "with an author" do
      let(:author_username) { "jo" }

      it { is_expected.not_to be_featured_first }
    end

    context "with the archive" do
      let(:archive) { true }

      it { is_expected.not_to be_featured_first }
    end
  end

  describe ".call" do
    subject(:result) do
      described_class.call(params: { blog_id: blog.id, **params }, **dependencies)
    end

    include_context "with a public blog"

    fab!(:tag) { Fabricate(:tag, name: "field-notes") }
    fab!(:hidden_tag) { Fabricate(:tag, name: "staff-notes") }
    fab!(:tag_group) do
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
    end
    fab!(:older_publication) do
      publish_article_tagged(tag, published_at: 3.days.ago, excerpt: "Notes on a needle")
    end
    fab!(:featured_publication) { publish_blog_article(published_at: 2.days.ago, featured: true) }
    fab!(:newer_publication) { publish_blog_article(published_at: 1.day.ago) }
    fab!(:private_publication) do
      publish_blog_article(
        Fabricate(:topic, category: Fabricate(:private_category, group: Group[:staff])),
      )
    end

    let(:blog) { Blog::Instance.default_blog }
    let(:params) { {} }
    let(:dependencies) { { guardian: Guardian.new } }

    def publish_article_tagged(tag, **attributes)
      publish_blog_article(Fabricate(:topic, category: blog_category, tags: [tag]), **attributes)
    end

    context "when the requested author has no public articles" do
      let(:params) { { author_username: private_publication.discussion_topic.user.username } }

      it { is_expected.to fail_a_policy(:requested_author_has_articles) }
    end

    context "when the requested author is the system user" do
      let(:params) { { author_username: Discourse.system_user.username } }

      before { newer_publication.discussion_topic.update!(user: Discourse.system_user) }

      it { is_expected.to fail_a_policy(:requested_author_has_articles) }
    end

    context "when the requested author doesn't exist" do
      let(:params) { { author_username: "nobody-here" } }

      it { is_expected.to fail_a_policy(:requested_author_has_articles) }
    end

    context "when the requested tag is not visible to everyone" do
      let(:params) { { tag_slug: hidden_tag.slug } }

      it { is_expected.to fail_a_policy(:requested_tag_is_visible) }
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "leaves out articles from other blogs" do
        other_blog = Blog::Instance.create!(name: "Engineering", slug: "engineering")
        newer_publication.update_columns(blog_id: other_blog.id)

        expect(result.listing[:publications]).to eq([featured_publication, older_publication])
      end

      it "leaves out standalone pages" do
        newer_publication.update_columns(page: true)

        expect(result.listing[:publications]).to eq([featured_publication, older_publication])
      end

      it "lists public articles with featured ones first, then newest first" do
        expect(result.listing).to eq(
          publications: [featured_publication, newer_publication, older_publication],
          has_more: false,
        )
      end
    end

    context "when an author is requested" do
      let(:author) { featured_publication.discussion_topic.user }
      let(:params) { { author_username: author.username.upcase } }

      before { newer_publication.discussion_topic.update!(user: author) }

      it "lists only their articles, newest first" do
        expect(result.author).to eq(author)
        expect(result.listing[:publications]).to eq([newer_publication, featured_publication])
      end

      it "includes articles they co-wrote" do
        older_publication.update_columns(co_author_ids: [author.id])

        expect(result.listing[:publications]).to eq(
          [newer_publication, featured_publication, older_publication],
        )
      end
    end

    context "when a group is requested" do
      fab!(:team) { Fabricate(:group, name: "team") }

      let(:params) { { author_username: "Team" } }

      before { newer_publication.update_columns(author_group_id: team.id) }

      it "lists only the articles credited to the group" do
        expect(result.author).to eq(team)
        expect(result.listing[:publications]).to eq([newer_publication])
      end
    end

    context "when a group whose name Ruby and the database lowercase differently is requested" do
      fab!(:group) do
        SiteSetting.unicode_usernames = true
        Fabricate(:group, name: "İstanbul")
      end

      let(:params) { { author_username: group.name } }

      before { newer_publication.update_columns(author_group_id: group.id) }

      it "finds the group by the name its byline links to" do
        expect(result.author).to eq(group)
      end
    end

    context "when the owner of an article credited to a group is requested" do
      let(:owner) { newer_publication.discussion_topic.user }
      let(:params) { { author_username: owner.username } }

      before do
        newer_publication.update_columns(author_group_id: Fabricate(:group).id)
        featured_publication.discussion_topic.update!(user: owner)
      end

      it "leaves that article off their page" do
        expect(result.listing[:publications]).to eq([featured_publication])
      end
    end

    context "when the chosen author of someone else's article is requested" do
      fab!(:ada, :user)

      let(:params) { { author_username: ada.username } }

      before { newer_publication.update_columns(author_user_id: ada.id) }

      it "lists the article on their page" do
        expect(result.listing[:publications]).to eq([newer_publication])
      end
    end

    context "when the owner of an article credited to someone else is requested" do
      let(:owner) { newer_publication.discussion_topic.user }
      let(:params) { { author_username: owner.username } }

      before do
        newer_publication.update_columns(author_user_id: Fabricate(:user).id)
        featured_publication.discussion_topic.update!(user: owner)
      end

      it "leaves that article off their page" do
        expect(result.listing[:publications]).to eq([featured_publication])
      end
    end

    context "when searching" do
      let(:params) { { query: "NEEDLE" } }

      it "lists only articles whose title or excerpt matches" do
        expect(result.listing[:publications]).to contain_exactly(older_publication)
      end
    end

    context "when a tag is requested" do
      let(:params) { { tag_slug: tag.slug } }

      it "lists only articles with that tag" do
        expect(result.tag).to eq(tag)
        expect(result.listing[:publications]).to contain_exactly(older_publication)
      end
    end

    context "when listing the archive" do
      let(:params) { { archive: true } }

      it "lists articles newest first regardless of featuring" do
        expect(result.listing[:publications]).to eq(
          [newer_publication, featured_publication, older_publication],
        )
      end
    end

    context "with more articles than fit on a page" do
      let(:params) { { page: 2 } }

      before { update_default_blog(posts_per_page: 1) }

      it "lists the requested page and reports that more follow" do
        expect(result.listing).to eq(publications: [newer_publication], has_more: true)
      end
    end
  end
end
