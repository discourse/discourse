# frozen_string_literal: true

module ::Blog
  class ArticleMetadata
    def initialize(publication, description:, revision: publication.article)
      @publication = publication
      @revision = revision
      @description = description
    end

    def image_url
      @revision.absolute_image_url
    end

    def image_alt
      @revision.data["cover_alt"].presence if @revision.cover?
    end

    def page?
      @revision.page?
    end

    def twitter_card
      image_url ? "summary_large_image" : "summary"
    end

    def published_time
      @publication.published_at&.iso8601
    end

    def modified_time
      @publication.article_updated_at&.iso8601
    end

    # Pages show no byline, so search engines don't get one either.
    def author
      return if page?
      people =
        @revision
          .authors(@publication.discussion_topic&.user)
          .map do |author, name|
            {
              "@type" => author.is_a?(Group) ? "Organization" : "Person",
              "name" => name,
              "url" =>
                "#{Configuration.base_url(@publication.blog)}#{Revision.author_path(author)}",
            }
          end
      people.many? ? people : people.first
    end

    def schema
      {
        "@context" => "https://schema.org",
        "@type" => page? ? "WebPage" : "BlogPosting",
        "headline" => @revision.title,
        "description" => @description,
        "url" => @publication.url,
        "mainEntityOfPage" => @publication.url,
        "datePublished" => published_time,
        "dateModified" => modified_time,
        "author" => author,
        "image" => image_url,
      }.compact.to_json
    end
  end
end
