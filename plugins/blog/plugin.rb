# frozen_string_literal: true

# name: blog
# about: A lightweight publication with Discourse authoring and live discussion.
# version: 0.1.0
# authors: Discourse
# url: https://github.com/discourse/discourse/tree/main/plugins/blog
# required_version: 3.6.0

enabled_site_setting :blog_enabled
register_asset "stylesheets/blog-editor.scss"
register_asset "stylesheets/blog-publication-panel.scss"
register_asset "stylesheets/blog-review.scss"
register_asset "stylesheets/blog-post-summary.scss"
register_asset "stylesheets/blog-discussion.scss"
register_asset "stylesheets/admin/blog-admin.scss", :admin
register_svg_icon "pen-to-square"
add_admin_route "blog.admin.title", "blog", use_new_show_route: true

module ::Blog
  PLUGIN_NAME = "blog"
end

require_relative "lib/blog/engine"

register_homepage(
  "blog",
  name: "blog.homepage_option",
  path: "/blog",
  route: "blog/articles#index",
  anonymous: true,
  server_side: true,
  enabled: -> { Blog::Configuration.public_enabled? && !Blog::Configuration.custom_domain? },
)

after_initialize do
  register_anonymous_cache_key :blogresponse do
    Blog::AnonymousResponses.cache_key(@request)
  end

  register_problem_check ProblemCheck::BlogNotReady

  # Automatic groups, like trust levels, are not who wrote an article.
  register_groups_callback_for_users_search_controller_action(
    :blog_author_groups,
  ) { |groups, _user| groups.where(automatic: false) }
  register_seedfu_fixtures(Rails.root.join("plugins/blog/db/fixtures"))

  if defined?(Rack::MiniProfiler)
    %w[/blog-highlight/ /blog/blog-highlight/].each do |path|
      Rack::MiniProfiler.config.skip_paths << "#{Discourse.base_path}#{path}"
    end
  end

  add_to_serializer(
    :site,
    :blogs,
    include_condition: -> { UpcomingChanges.enabled?(:blog_enabled) },
  ) do
    blogs = Blog::Instance.cached
    blogs = blogs.select(&:published) if !scope.is_blog_contributor?
    blogs.map do |blog|
      {
        id: blog.id,
        name: blog.name,
        base_url: Blog::Configuration.base_url(blog),
        category_id: blog.category_id,
        path_format: blog.path_format,
        is_default: blog.is_default,
      }
    end
  end
  add_to_serializer(:current_user, :can_blog_edit) { scope.is_blog_contributor? }
  reloadable_patch { ::Guardian.prepend(Blog::GuardianExtensions) }
  reloadable_patch { ::Topic.prepend(Blog::TopicExtensions) }
  reloadable_patch { ::Post.prepend(Blog::PostExtensions) }
  if defined?(::Middleware::EnforceHostname)
    reloadable_patch { ::Middleware::EnforceHostname.prepend(Blog::EnforceHostnameExtension) }
  end

  Rails.application.config.filter_parameters += [:review_token]

  # Article titles like "Contact" are shorter than a forum topic title needs to be.
  register_modifier(:min_topic_title_length) do |min_length, topic|
    topic.blog_article_topic? ? 1 : min_length
  end

  # While an article is live it is the canonical page, so its topic stays out of the forum sitemap.
  register_modifier(:sitemap_topics_query) do |topics|
    topics.where.not(id: Blog::Publication.publicly_visible.select(:discussion_topic_id))
  end

  add_to_serializer(
    :post,
    :blog_article,
    include_condition: -> do
      object.is_first_post? && object.word_count.to_i >= 250 &&
        Blog::Configuration.public_enabled? &&
        Blog::Instance.category_ids.include?(object.topic.category_id)
    end,
  ) do
    if publication = object.topic.blog_live_publication
      {
        url: publication.url,
        excerpt: publication.display_excerpt,
        blog_name: publication.blog.name,
      }
    end
  end

  add_to_serializer(
    :topic_view,
    :blog_publication,
    include_condition: -> { !blog_publication.nil? },
  ) do
    unless instance_variable_defined?(:@blog_publication)
      publication = Blog::Publication.editable_for(object.topic, scope)
      @blog_publication =
        if publication
          Blog::PublicationSerializer.new(
            publication,
            scope:,
            root: false,
            viewed_topic: object.topic,
          ).as_json
        end
    end
    @blog_publication
  end

  # "New draft" sends the blog the editor was viewing, and "New page" that it is a page.
  add_permitted_post_create_param(:blog_id)
  add_permitted_post_create_param(:blog_page)
  on(:topic_created) do |topic, opts, user|
    next if user.nil?
    next if opts[:blog_id].blank? && opts[:blog_page].blank?
    Blog::Publication::StartOnBlog.call(
      params: {
        topic_id: topic.id,
        blog_id: opts[:blog_id],
        page: opts[:blog_page],
      },
      guardian: user.guardian,
    )
  end

  on(:site_setting_changed) do |name|
    Blog::ManagedCategories.sync_role_access if Blog::Roles::SETTINGS.include?(name.to_sym)
  end

  Discourse::Application.routes.prepend(&Blog::Routes::DRAW)

  reloadable_patch { ::TopicView.prepend(Blog::TopicViewExtension) }
  reloadable_patch { ::TopicEmbed.singleton_class.prepend(Blog::TopicEmbedExtension) }
end
