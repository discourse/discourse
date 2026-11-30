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

    # Brings the site's embedding in step with its blogs. Hosts are added before
    # stale ones go, because core resets its embedding settings when the last
    # host is removed.
    def self.sync
      DistributedMutex.synchronize(MUTEX_KEY) do
        blogs = Instance.where(show_discussion: true).to_a
        on_domains = blogs.select { |blog| Configuration.custom_domain?(blog) }
        added = on_domains.filter_map { |blog| add_host(blog) if !host_allowed?(blog) }
        kept = remove_own_hosts(except: on_domains.map { |blog| host(blog) })
        PluginStore.set(PLUGIN_NAME, HOST_IDS_KEY, kept + added)
        enable_full_app if blogs.present? && !SiteSetting.embed_full_app
      end
    end

    # The frame sends only its origin to another site, so the host must allow every path.
    def self.host_allowed?(blog)
      EmbeddableHost.record_for_url("#{blog.url}/").present?
    end
    private_class_method :host_allowed?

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

    # Only hosts added here are removed, so an admin's own embedding hosts stay.
    def self.remove_own_hosts(except:)
      own = EmbeddableHost.where(id: PluginStore.get(PLUGIN_NAME, HOST_IDS_KEY) || [])
      stale, kept = own.partition { |embeddable_host| except.exclude?(embeddable_host.host) }
      stale.each(&:destroy!)
      kept.map(&:id)
    end
    private_class_method :remove_own_hosts

    def self.enable_full_app
      SiteSetting.set_and_log(:embed_full_app, true, Discourse.system_user)
    end
    private_class_method :enable_full_app
  end
end
