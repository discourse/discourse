# frozen_string_literal: true

module ::Blog
  # What core embedding needs before an article can show its discussion. Every
  # blog needs the full app embed. A blog on its own domain also needs an
  # embedding host, because another origin may not frame the community without one.
  module DiscussionEmbedding
    HOST_IDS_KEY = "discussion_embeddable_host_ids"
    MUTEX_KEY = "blog_discussion_embedding"

    def self.embeddable?(blog)
      return false if !blog.show_discussion || !SiteSetting.embed_full_app
      return true if !Configuration.custom_domain?(blog) || SiteSetting.embed_any_origin
      host_allowed?(blog)
    end

    # Articles can only link to their discussion until an admin turns on the full app embed.
    def self.needs_full_app?(blog)
      blog.show_discussion && !SiteSetting.embed_full_app && !full_app_awaits_blogs?
    end

    # A blog's embedding host is only there so its articles can frame their
    # discussion. Its pages are never imported as topics.
    def self.blog_page?(url)
      embeddable_host = EmbeddableHost.record_for_url(url)
      return false if embeddable_host.blank?
      Instance.where.not(url: nil).any? { |blog| host(blog).casecmp?(embeddable_host.host) }
    end

    # Brings the site's embedding in step with its blogs.
    def self.sync
      DistributedMutex.synchronize(MUTEX_KEY) do
        on_domains =
          Instance.where(show_discussion: true).select { |blog| Configuration.custom_domain?(blog) }
        added = on_domains.filter_map { |blog| add_host(blog) if needs_host?(blog) }
        kept = remove_own_hosts(except: on_domains.map { |blog| host(blog) })
        PluginStore.set(PLUGIN_NAME, HOST_IDS_KEY, kept + added)
        enable_full_app if Instance.exists?(show_discussion: true) && full_app_awaits_blogs?
      end
    end

    # The frame sends only its origin to another site, so the host must allow every path.
    def self.host_allowed?(blog)
      EmbeddableHost.record_for_url("#{blog.url}/").present?
    end
    private_class_method :host_allowed?

    def self.needs_host?(blog)
      !SiteSetting.embed_any_origin && !host_allowed?(blog)
    end
    private_class_method :needs_host?

    def self.host(blog)
      uri = URI(blog.url)
      uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}"
    end
    private_class_method :host

    # An embedding host needs a category, which a blog gets when it first publishes.
    def self.add_host(blog)
      return if blog.category_id.nil?
      embeddable_host = EmbeddableHost.create(host: host(blog), category_id: blog.category_id)
      embeddable_host.id if embeddable_host.persisted?
    end
    private_class_method :add_host

    # Only hosts added here are removed, so an admin's own embedding hosts stay. They
    # are deleted without callbacks, because core resets the site's embedding
    # settings when the last host is destroyed.
    def self.remove_own_hosts(except:)
      own = EmbeddableHost.where(id: own_host_ids)
      stale, kept = own.partition { |embeddable_host| except.exclude?(embeddable_host.host) }
      stale.each(&:delete)
      EmbeddableHost.clear_cache! if stale.present?
      kept.map(&:id)
    end
    private_class_method :remove_own_hosts

    def self.own_host_ids
      PluginStore.get(PLUGIN_NAME, HOST_IDS_KEY) || []
    end
    private_class_method :own_host_ids

    # The full app embed reaches every embedding host, so it waits until the blog
    # added them all. Once anybody has changed the setting, it is left to the admin.
    def self.full_app_awaits_blogs?
      return false if SiteSetting.embed_full_app || SiteSetting.embed_any_origin
      return false if EmbeddableHost.where.not(id: own_host_ids).exists?
      !UserHistory.exists?(
        action: UserHistory.actions[:change_site_setting],
        subject: "embed_full_app",
      )
    end
    private_class_method :full_app_awaits_blogs?

    def self.enable_full_app
      SiteSetting.set_and_log(:embed_full_app, true, Discourse.system_user)
    end
    private_class_method :enable_full_app
  end
end
