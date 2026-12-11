# frozen_string_literal: true

RSpec.describe JsonApiKit::Resource::Surface do
  subject(:surface) { described_class.new(resource_class, edition:) }

  let(:changes) { [] }
  let(:edition) { JsonApiKit::Edition.new(changes) }
  let(:badge_resource) do
    Class.new(JsonApiKit::Resource) do
      model Badge
      type :badges
      attribute :name, :string
    end
  end
  let(:user_resource) do
    badges = badge_resource
    Class.new(JsonApiKit::Resource) do
      model User
      type :users
      attribute :username, :string
      has_many :featured_badges, resource: badges
    end
  end
  let(:resource_class) do
    users = user_resource
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :discussion_topics
      addressable false

      attribute :topic_title, :string, writable: true
      attribute :secret_note,
                :string,
                readable: ->(_guardian) { raise "must not evaluate readable" }
      attribute :record_secret,
                :string,
                readable: ->(_guardian, _record) { raise "must not evaluate per-record readable" }

      has_one :first_poster,
              resource: users,
              readable: ->(_guardian) { raise "must not evaluate relationship readable" }
      includes :first_poster, "first_poster.featured_badges"

      sort :topic_title
      sort :score
      sort "first_poster.display_name"
      default_sort "first_poster.display_name" => :desc

      filter :created_after, &:itself

      anchor :topic_title
      anchor :cursor_key

      page default: 25, max: 100
    end
  end
  let(:tested_sort) { surface.sorts.last }
  let(:collection_input) do
    JsonApiKit::Request::Input::Collection.new(
      { "sort" => tested_sort },
      resource: resource_class.new(guardian: Guardian.new, edition:),
      edition:,
    )
  end

  it "exposes wire metadata without evaluating readable procs or running SQL" do
    expect(
      track_sql_queries do
        expect(surface).to have_attributes(
          type: "discussionTopics",
          addressable?: false,
          page_limits: have_attributes(size: 25, max: 100),
          attributes: [
            have_attributes(
              name: "topicTitle",
              declaration: be_a(JsonApiKit::Declarations::Attribute),
            ),
            have_attributes(
              name: "secretNote",
              declaration: be_a(JsonApiKit::Declarations::Attribute),
            ),
            have_attributes(
              name: "recordSecret",
              declaration: be_a(JsonApiKit::Declarations::Attribute),
            ),
          ],
          relationships: [
            have_attributes(
              name: "firstPoster",
              declaration: have_attributes(resource: user_resource),
            ),
          ],
          relationship_parameter_names: %w[firstPosterId],
          sorts: %w[topicTitle score firstPoster.displayName],
          filters: %w[createdAfter],
          anchors: %w[topicTitle cursorKey],
          default_ordering: {
            "firstPoster.displayName" => :desc,
          },
          include_paths: %w[firstPoster firstPoster.featuredBadges],
          include_targets: {
            "firstPoster" => user_resource,
            "firstPoster.featuredBadges" => badge_resource,
          },
          included_resources: [user_resource, badge_resource],
        )
      end,
    ).to be_empty
  end

  it "emits dotted sort names accepted by Request::Input::Collection" do
    expect(collection_input).not_to be_invalid
  end

  context "when a three-level include path has no declared two-level prefix" do
    subject(:category_surface) { described_class.new(category_resource, edition:) }

    let(:category_resource) do
      topics = resource_class
      Class.new(JsonApiKit::Resource) do
        model Category
        type :categories
        has_many :latest_topics, resource: topics
        includes "latest_topics.first_poster.featured_badges"
      end
    end

    it "includes the intermediate resource without making it an include target" do
      expect(category_surface).to have_attributes(
        include_paths: %w[latestTopics latestTopics.firstPoster.featuredBadges],
        include_targets: {
          "latestTopics" => resource_class,
          "latestTopics.firstPoster.featuredBadges" => badge_resource,
        },
        included_resources: [resource_class, user_resource, badge_resource],
      )
    end
  end

  context "with a historical edition containing pure renames and removed sorts and filters" do
    let(:changes) do
      [
        Class
          .new(JsonApiKit::VersionChange) do
            renamed_type from: :forum_topics, to: :discussion_topics
            resource :discussion_topics do
              renamed_attribute from: :heading, to: :topic_title
              renamed_relationship from: :author, to: :first_poster
              renamed_sort from: :"author.display_name", to: :"first_poster.display_name"
              removed_filter(:legacy_tag) { |scope, _value| scope }
              removed_sort :legacy_rank
              changed_default_sort from: { legacy_rank: :asc }
            end
          end
          .new(__FILE__),
      ]
    end
    let(:tested_sort) { "author.displayName" }

    it "translates wire names, removed parameters, defaults, and include paths" do
      expect(surface).to have_attributes(
        type: "forumTopics",
        attributes: [
          have_attributes(name: "heading"),
          have_attributes(name: "secretNote"),
          have_attributes(name: "recordSecret"),
        ],
        relationships: [have_attributes(name: "author")],
        sorts: %w[heading score author.displayName legacyRank],
        filters: %w[createdAfter legacyTag],
        anchors: %w[heading cursorKey],
        default_ordering: {
          "legacyRank" => :asc,
        },
        include_paths: %w[author author.featuredBadges],
        include_targets: {
          "author" => user_resource,
          "author.featuredBadges" => badge_resource,
        },
      )
    end

    it "accepts the historical dotted sort in Request::Input::Collection" do
      expect(collection_input).not_to be_invalid
    end
  end

  context "when a historical converter affects an attribute, sort, or anchor" do
    let(:changes) do
      target = converted_name
      [
        Class
          .new(JsonApiKit::VersionChange) do
            resource :discussion_topics do
              renamed_attribute from: :legacy_name,
                                to: target,
                                up: :upcase.to_proc,
                                down: :downcase.to_proc
            end
          end
          .new(__FILE__),
      ]
    end

    context "when an attribute converts" do
      let(:converted_name) { :topic_title }

      it "raises UnsupportedEdition" do
        expect { surface }.to raise_error(described_class::UnsupportedEdition, /topic_title/)
      end
    end

    context "when a non-attribute sort converts" do
      let(:converted_name) { :score }

      it "raises UnsupportedEdition" do
        expect { surface }.to raise_error(described_class::UnsupportedEdition, /score/)
      end
    end

    context "when a non-attribute anchor converts" do
      let(:converted_name) { :cursor_key }

      it "raises UnsupportedEdition" do
        expect { surface }.to raise_error(described_class::UnsupportedEdition, /cursor_key/)
      end
    end
  end
end
