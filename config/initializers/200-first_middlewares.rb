# frozen_string_literal: true

# we want MessageBus to be close to the front
# this is important cause the vast majority of web requests go to it
# this allows us to avoid full middleware crawls each time
#
# We aren't manipulating the middleware stack directly because of
# https://github.com/rails/rails/pull/27936

Rails.configuration.middleware.unshift(MessageBus::Rack::Middleware)

# no reason to track this in development, that is 300+ redis calls saved per
# page view (we serve assets through the application in development)
if !Rails.env.development? || ENV["TRACK_REQUESTS"]
  require "middleware/request_tracker"
  Rails.configuration.middleware.unshift(Middleware::RequestTracker)
  Rails.configuration.middleware.move_before(Middleware::RequestTracker, ActionDispatch::RemoteIp)

  MethodProfiler.ensure_discourse_instrumentation! if GlobalSetting.enable_performance_http_headers
end

require "middleware/overload_protections"
Rails.configuration.middleware.unshift(Middleware::OverloadProtections)

require "middleware/processing_request"
Rails.configuration.middleware.unshift(Middleware::ProcessingRequest)

if Rails.env.test?
  # In test mode we can't insert/remove middlewares
  # Therefore we insert a small helper which effectively switches the multisite
  # middleware on/off based on the Rails.configuration.multisite value
  class TestMultisiteMiddleware < RailsMultisite::Middleware
    def call(env)
      return @app.call(env) if !Rails.configuration.multisite
      super(env)
    end
  end

  Rails.configuration.middleware.unshift TestMultisiteMiddleware,
                                         RailsMultisite::DiscoursePatches.config

  class BlockRequestsMiddleware
    RSPEC_CURRENT_EXAMPLE_COOKIE_STRING = "rspec_current_example_location"
    RESET_PAGE_PATH = "/__system_spec_reset__"
    WARM_MUTEX = Mutex.new
    WARM_REPLAY_MAX_BYTES = 5_000_000

    cattr_accessor :current_example_location

    @@block_requests = false
    @@warm_replay_stash = nil
    @@last_html_csp_key = ""

    def self.block_requests!
      @@block_requests = true
    end

    def self.allow_requests!
      @@block_requests = false
    end

    def self.warm_runtime_enabled?
      ENV["DISCOURSE_WARM_SYSTEM_RUNTIME"] == "1"
    end

    def self.normalized_csp_key(headers)
      csp = headers["Content-Security-Policy"] || headers["content-security-policy"]
      report_only =
        headers["Content-Security-Policy-Report-Only"] ||
          headers["content-security-policy-report-only"]
      [csp, report_only].map do |value|
          value.to_s.gsub(/'nonce-[^']*'/, "'nonce-'").gsub(/\s+/, " ").strip
        end
        .join("||")
    end

    def self.last_html_csp_key
      WARM_MUTEX.synchronize { @@last_html_csp_key }
    end

    def self.last_html_csp_key=(value)
      WARM_MUTEX.synchronize { @@last_html_csp_key = value.to_s }
    end

    def self.stash_warm_replay(path_with_query:, status:, headers:, body:)
      WARM_MUTEX.synchronize do
        @@warm_replay_stash = { path_with_query:, status:, headers:, body: }
      end
    end

    def self.pop_warm_replay(path_with_query)
      WARM_MUTEX.synchronize do
        if @@warm_replay_stash && @@warm_replay_stash[:path_with_query] == path_with_query
          stash = @@warm_replay_stash
          @@warm_replay_stash = nil
          stash
        end
      end
    end

    def self.clear_warm_replay!
      WARM_MUTEX.synchronize { @@warm_replay_stash = nil }
    end

    def initialize(app)
      @app = app
    end

    def call(env)
      request = Rack::Request.new(env)

      if @@block_requests && request.get? && request.path == RESET_PAGE_PATH
        return [
          200,
          { "content-type" => "text/html", "cache-control" => "no-store" },
          ['<!doctype html><meta name="mini-capybara-reset" content="1">']
        ]
      end

      if @@block_requests ||
           (
             request.xhr? && self.class.current_example_location.present? &&
               self.class.current_example_location !=
                 request.cookies[RSPEC_CURRENT_EXAMPLE_COOKIE_STRING]
           )
        return [
          503,
          { "Content-Type" => "text/plain" },
          [
            "Blocked by BlockRequestsMiddleware for requests initiated by #{request.cookies[RSPEC_CURRENT_EXAMPLE_COOKIE_STRING]} when running #{self.class.current_example_location}",
          ]
        ]
      end

      warm_enabled = self.class.warm_runtime_enabled?
      warm_visit = warm_enabled && request.get? && env["HTTP_X_DISCOURSE_WARM_VISIT"] == "1"
      document_navigation =
        env["HTTP_SEC_FETCH_MODE"] == "navigate" && env["HTTP_SEC_FETCH_DEST"] == "document"

      if warm_enabled && request.get? && !warm_visit && !request.xhr? && document_navigation &&
           env["HTTP_ACCEPT"]&.include?("text/html")
        if (replayed = self.class.pop_warm_replay(request.fullpath))
          replayed_headers = replayed[:headers].dup
          if replayed_headers["Content-Type"]&.match?(/html/)
            self.class.last_html_csp_key = self.class.normalized_csp_key(replayed_headers)
          end
          return replayed[:status], replayed_headers, replayed[:body]
        end
      end

      status, headers, body = @app.call(env)
      if headers["Content-Type"]&.match?(/html/) && BlockRequestsMiddleware.current_example_location
        headers["Set-Cookie"] = [
          headers["Set-Cookie"],
          "#{RSPEC_CURRENT_EXAMPLE_COOKIE_STRING}=#{BlockRequestsMiddleware.current_example_location}; path=/;",
        ].compact.join("\n")
      end

      if warm_visit
        headers["X-Discourse-Warm-Csp"] = self.class.normalized_csp_key(headers)
        chunks = []
        total_bytes = 0
        body.each do |chunk|
          str = chunk.to_s
          total_bytes += str.bytesize
          chunks << str
        end
        body.close if body.respond_to?(:close)
        if total_bytes < WARM_REPLAY_MAX_BYTES
          self.class.stash_warm_replay(
            path_with_query: request.fullpath,
            status:,
            headers: headers.dup,
            body: chunks,
          )
        end
        return status, headers, chunks
      elsif warm_enabled && document_navigation && headers["Content-Type"]&.match?(/html/)
        self.class.last_html_csp_key = self.class.normalized_csp_key(headers)
      end

      [status, headers, body]
    end
  end

  Rails.configuration.middleware.unshift BlockRequestsMiddleware
elsif Rails.configuration.multisite
  # Never list site hostnames: `__ws` would serve one site's pages on another's origin.
  RailsMultisite::ConnectionManagement.asset_hostnames = GlobalSetting.cdn_hostnames

  # Multisite needs to be first, because the request tracker and message bus rely on it
  Rails.configuration.middleware.unshift RailsMultisite::Middleware,
                                         RailsMultisite::DiscoursePatches.config
  Rails.configuration.middleware.delete ActionDispatch::Executor

  if defined?(RailsFailover::ActiveRecord) && Rails.configuration.active_record_rails_failover
    Rails.configuration.middleware.insert_after(
      RailsMultisite::Middleware,
      RailsFailover::ActiveRecord::Middleware,
    )
  end

  if Rails.env.development?
    # Automatically allow development multisite hosts
    RailsMultisite::ConnectionManagement.instance.db_spec_cache.each do |db, specification|
      next if db == "default"
      Rails.configuration.hosts.concat(specification.spec.configuration_hash[:host_names])
    end
  end
elsif defined?(RailsFailover::ActiveRecord) && Rails.configuration.active_record_rails_failover
  Rails.configuration.middleware.insert_before(
    MessageBus::Rack::Middleware,
    RailsFailover::ActiveRecord::Middleware,
  )
end
