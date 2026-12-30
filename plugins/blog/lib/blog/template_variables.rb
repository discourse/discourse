# frozen_string_literal: true

module ::Blog
  class TemplateVariables
    MAX_TAGS = 100

    def initialize(
      title: nil,
      preview_token: nil,
      path: "/",
      publications: [],
      page: 1,
      more: false,
      query: nil,
      archive: false,
      tag: nil,
      author: nil,
      article: nil,
      related: -> { [] },
      blog: Instance.default_blog
    )
      @blog = blog
      @title = title
      @preview_token = preview_token
      @path = path
      @publications = publications
      @page = page
      @more = more
      @query = query
      @archive = archive
      @tag = tag
      @author = author
      @article = article
      @related = related
    end

    def to_h
      assigns.merge("related_articles" => related_articles)
    end

    # What templates render with. Liquid calls a lambda the first time a template
    # reads its variable, so `related` is only called for themes that show it.
    def assigns
      @assigns ||= {
        "site" => site,
        "page" => page,
        "labels" => I18n.t("blog").select { |_, value| value.is_a?(String) }.stringify_keys,
        "articles" => summaries(@publications),
        "article" => @article&.to_h,
        "related_articles" => -> { related_articles },
      }
    end

    def description
      return @blog.description if description_cooked.blank?
      Nokogiri::HTML5.fragment(description_cooked).text.squish
    end

    private

    def related_articles
      @related_articles ||= summaries(related_publications)
    end

    def related_publications
      @related_publications ||= @related.call
    end

    def summaries(publications)
      publications.each_with_index.map do |publication, index|
        ArticleVariables.new(
          publication,
          preview_token: @preview_token,
          credited_users:,
          author_groups:,
          visible_tags:,
        ).summary(index:)
      end
    end

    def cards
      @publications + related_publications
    end

    def site
      {
        "title" => @blog.name,
        "description" => @blog.description,
        "url" => url("/"),
        "archive_url" => url("/archive"),
        "about_url" => url("/about"),
        "feed_url" => url("/feed.xml"),
        "community_url" => Discourse.base_url,
        "tags" => tags,
        "editor_url" => "#{Discourse.base_url}/blog-editor",
        "about_html" =>
          TemplateRenderer::Html.new(PrettyText.cook(@blog.about.presence || @blog.description)),
      }
    end

    # The tags readers can browse the blog by: those on its public articles.
    def tags
      topic_ids =
        Publication.publicly_visible.where(blog_id: @blog.id).articles.select(:discussion_topic_id)
      Tag
        .visible(Guardian.new)
        .where(id: TopicTag.where(topic_id: topic_ids).select(:tag_id))
        .order("tags.name")
        .limit(MAX_TAGS)
        .map { |tag| { "name" => tag.name, "url" => url("/tag/#{tag.slug}") } }
    end

    def page
      {
        "title" => @title,
        "heading" => heading,
        "eyebrow" => eyebrow,
        "description" => description,
        "description_html" => description_html,
        "author" => author,
        "archive" => @archive,
        "query" => @query,
        "preview_token" => @preview_token,
        "previous_url" => (page_url(@page - 1) if @page > 1),
        "next_url" => (page_url(@page + 1) if @more),
      }
    end

    def heading
      return I18n.t("blog.archive") if @archive
      return Revision.author_name(@author) if @author
      @tag&.name || @blog.name
    end

    def eyebrow
      return I18n.t("blog.tagged", tag: @tag.name) if @tag
      return I18n.t("blog.author") if @author
      I18n.t("blog.from_the_blog")
    end

    def author
      return if !@author
      {
        "name" => Revision.author_name(@author),
        "username" => @author.try(:username) || @author.name,
        "url" => url(Revision.author_path(@author)),
        "avatar_url" => Revision.author_avatar_url(@author, size: 240),
        "bio_html" => (TemplateRenderer::Html.new(ArticleHtml.render(author_bio)) if author_bio),
      }
    end

    def description_html
      if description_cooked.present?
        TemplateRenderer::Html.new(ArticleHtml.render(description_cooked))
      elsif !@author && @blog.description.present?
        TemplateRenderer::Html.new("<p>#{ERB::Util.html_escape(@blog.description)}</p>")
      end
    end

    def description_cooked
      @tag&.description_cooked || author_bio
    end

    # Bylines are public, but a bio follows the profile's or the group's visibility.
    # Public profiles of inactive users show no bio either.
    def author_bio
      return group_bio if @author.is_a?(Group)
      return if !@author&.active? || !Guardian.new.can_see_profile?(@author)
      @author.user_profile&.bio_cooked.presence
    end

    def group_bio
      @author.bio_cooked.presence if Guardian.new.can_see_group?(@author)
    end

    # One query for every card's chosen author and co-authors.
    def credited_users
      @credited_users ||=
        User.where(id: cards.flat_map { _1.article.credited_user_ids }).index_by(&:id)
    end

    # One query for every card's author group.
    def author_groups
      @author_groups ||=
        Group
          .includes(:flair_upload)
          .where(id: cards.filter_map { _1.article.author_group_id })
          .index_by(&:id)
    end

    # One query for every card's tags.
    def visible_tags
      @visible_tags ||=
        Tag
          .visible(Guardian.new)
          .where(name: cards.flat_map { Array(_1.article.data["tags"]) })
          .index_by(&:name)
    end

    def page_url(number)
      url("#{@path}?#{{ page: number, q: @query.presence }.compact.to_query}")
    end

    def url(path)
      Configuration.url(path, blog: @blog, preview_token: @preview_token)
    end
  end
end
